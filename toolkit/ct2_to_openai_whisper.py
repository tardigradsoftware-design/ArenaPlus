#!/usr/bin/env python3
"""faster-whisper (CTranslate2) modelini openai-whisper .pt checkpoint'ine çevirir.

Neden: openai-whisper ağırlıkları (openaipublic.azureedge.net) ve Hugging Face bu sandbox'ta
engelli; elimizde npm'den gelen CTranslate2 (int8) Whisper modeli var. int8 ağırlıklar satır
ölçekleriyle float32'ye geri açılır (int8 modelle aynı kalite).

    python3 ct2_to_openai_whisper.py <ct2-model-klasörü> <çıktı.pt>

Not: load_model(<yol>) ile yüklenen modellerde openai-whisper hizalama başlıklarını (alignment
heads) varsayılana alır; kelime zamanları biraz daha kabadır.
"""
import re, struct, sys
import numpy as np
import torch

DT = {0: np.float32, 1: np.int8, 2: np.int16, 3: np.int32, 4: np.float16}


def _str(f):
    n = struct.unpack('<H', f.read(2))[0]
    return f.read(n).rstrip(b'\0').decode()


def load_ct2(path):
    with open(path, 'rb') as f:
        ver = struct.unpack('<I', f.read(4))[0]
        if ver < 4:
            raise SystemExit(f'desteklenmeyen CTranslate2 model sürümü: {ver}')
        spec = _str(f)
        struct.unpack('<I', f.read(4))
        if spec != 'WhisperSpec':
            raise SystemExit(f'Whisper modeli değil: {spec}')
        out = {}
        for _ in range(struct.unpack('<I', f.read(4))[0]):
            name = _str(f)
            rank = struct.unpack('<B', f.read(1))[0]
            dims = struct.unpack('<' + 'I' * rank, f.read(4 * rank)) if rank else ()
            dt = struct.unpack('<B', f.read(1))[0]
            nbytes = struct.unpack('<I', f.read(4))[0]
            if dt not in DT:
                raise SystemExit(f'desteklenmeyen veri tipi {dt} ({name})')
            out[name] = np.frombuffer(f.read(nbytes), dtype=DT[dt]).reshape(dims)
    return out


def main(src, dst):
    v = load_ct2(f'{src}/model.bin')

    def w(name):  # dequantize: w = q / scale (satır başına ölçek)
        a = v[name]
        s = v.get(name + '_scale')
        if s is not None:
            a = a.astype(np.float32) / s.reshape((-1,) + (1,) * (a.ndim - 1))
        return torch.from_numpy(np.ascontiguousarray(a, dtype=np.float32))

    def layers(prefix):
        pat = re.compile(rf'^{prefix}/layer_(\d+)/')
        return sorted({int(m.group(1)) for k in v if (m := pat.match(k))})

    sd = {}

    def ln(dst_name, src_name):
        sd[dst_name + '.weight'] = w(src_name + '/gamma')
        sd[dst_name + '.bias'] = w(src_name + '/beta')

    def lin(dst_name, src_name, bias=True):
        sd[dst_name + '.weight'] = w(src_name + '/weight')
        if bias:
            sd[dst_name + '.bias'] = w(src_name + '/bias')

    def self_attn(dst, src, n):
        W, B = w(src + '/linear_0/weight'), w(src + '/linear_0/bias')
        sd[dst + '.query.weight'], sd[dst + '.key.weight'], sd[dst + '.value.weight'] = W[:n], W[n:2 * n], W[2 * n:]
        sd[dst + '.query.bias'], sd[dst + '.value.bias'] = B[:n], B[2 * n:]
        lin(dst + '.out', src + '/linear_1')

    n = v['encoder/layer_norm/gamma'].shape[0]
    enc, dec = layers('encoder'), layers('decoder')

    lin('encoder.conv1', 'encoder/conv1')
    lin('encoder.conv2', 'encoder/conv2')
    sd['encoder.positional_embedding'] = w('encoder/position_encodings/encodings')
    for i in enc:
        p, q = f'encoder.blocks.{i}', f'encoder/layer_{i}'
        self_attn(p + '.attn', q + '/self_attention', n)
        ln(p + '.attn_ln', q + '/self_attention/layer_norm')
        lin(p + '.mlp.0', q + '/ffn/linear_0')
        lin(p + '.mlp.2', q + '/ffn/linear_1')
        ln(p + '.mlp_ln', q + '/ffn/layer_norm')
    ln('encoder.ln_post', 'encoder/layer_norm')

    sd['decoder.token_embedding.weight'] = w('decoder/embeddings/weight')
    sd['decoder.positional_embedding'] = w('decoder/position_encodings/encodings')
    for i in dec:
        p, q = f'decoder.blocks.{i}', f'decoder/layer_{i}'
        self_attn(p + '.attn', q + '/self_attention', n)
        ln(p + '.attn_ln', q + '/self_attention/layer_norm')
        lin(p + '.cross_attn.query', q + '/attention/linear_0')
        KV, KVB = w(q + '/attention/linear_1/weight'), w(q + '/attention/linear_1/bias')
        sd[p + '.cross_attn.key.weight'], sd[p + '.cross_attn.value.weight'] = KV[:n], KV[n:]
        sd[p + '.cross_attn.value.bias'] = KVB[n:]
        lin(p + '.cross_attn.out', q + '/attention/linear_2')
        ln(p + '.cross_attn_ln', q + '/attention/layer_norm')
        lin(p + '.mlp.0', q + '/ffn/linear_0')
        lin(p + '.mlp.2', q + '/ffn/linear_1')
        ln(p + '.mlp_ln', q + '/ffn/layer_norm')
    ln('decoder.ln', 'decoder/layer_norm')

    dims = dict(
        n_mels=int(v['encoder/conv1/weight'].shape[1]),
        n_audio_ctx=int(v['encoder/position_encodings/encodings'].shape[0]),
        n_audio_state=n, n_audio_head=int(v['encoder/num_heads']), n_audio_layer=len(enc),
        n_vocab=int(v['decoder/embeddings/weight'].shape[0]),
        n_text_ctx=int(v['decoder/position_encodings/encodings'].shape[0]),
        n_text_state=n, n_text_head=int(v['decoder/num_heads']), n_text_layer=len(dec),
    )
    # doğrulama: openai-whisper modeline birebir yüklenmeli
    from whisper.model import ModelDimensions, Whisper
    Whisper(ModelDimensions(**dims)).load_state_dict(sd, strict=True)
    torch.save({'dims': dims, 'model_state_dict': {k: t.half() for k, t in sd.items()}}, dst)
    print(f'ok: {dst} {dims}')


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    main(sys.argv[1], sys.argv[2])
