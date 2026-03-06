#!/usr/bin/env python3
"""
Convert pyannote segmentation and ECAPA-TDNN speaker embedding models to CoreML.

Prerequisites:
    - Python 3.12 (coremltools native extensions require it)
    - python3.12 -m venv .venv && source .venv/bin/activate
    - pip install torch pyannote.audio "coremltools>=8.0,<9.0" speechbrain

Usage:
    python scripts/convert_models.py --hf-token YOUR_HF_TOKEN
"""

import argparse
import os
import sys
import warnings
from pathlib import Path

warnings.filterwarnings("ignore")


def get_default_output_dir():
    return str(
        Path.home()
        / "Library"
        / "Application Support"
        / "STTLocal"
        / "DiarizationModels"
    )


def convert_segmentation(hf_token: str, output_dir: str):
    import torch
    import torch.nn.functional as F
    import coremltools as ct
    from pyannote.audio import Model

    # Try community mirror first (no gated access approval needed)
    repos = [
        "collinbarnwell/pyannote-segmentation-30",
        "pyannote/segmentation-3.0",
    ]

    model = None
    for repo_id in repos:
        try:
            print(f"  Loading from {repo_id}...")
            model = Model.from_pretrained(repo_id, token=hf_token)
            print(f"  Loaded from {repo_id}")
            break
        except Exception as e:
            print(f"  Could not load from {repo_id}: {e}")

    if model is None:
        raise RuntimeError("Could not load segmentation model from any source.")

    model.eval()

    # Freeze SincNet parametric filterbank into standard Conv1d
    # (coremltools cannot convert the asteroid ParamSincFB directly)
    class FrozenSegModel(torch.nn.Module):
        def __init__(self, m):
            super().__init__()
            sn = m.sincnet
            fb = sn.conv1d[0].filterbank
            with torch.no_grad():
                sinc_filters = fb.filters()
            self.sinc_conv = torch.nn.Conv1d(
                1, sinc_filters.shape[0],
                kernel_size=sinc_filters.shape[2],
                stride=fb.stride, padding=0, bias=False,
            )
            self.sinc_conv.weight = torch.nn.Parameter(sinc_filters, requires_grad=False)
            self.wav_norm = sn.wav_norm1d
            self.norm0 = sn.norm1d[0]; self.pool0 = sn.pool1d[0]
            self.conv1 = sn.conv1d[1]; self.norm1 = sn.norm1d[1]; self.pool1 = sn.pool1d[1]
            self.conv2 = sn.conv1d[2]; self.norm2 = sn.norm1d[2]; self.pool2 = sn.pool1d[2]
            self.lstm = m.lstm
            self.linear0 = m.linear[0]; self.linear1 = m.linear[1]
            self.classifier = m.classifier

        def forward(self, x):
            x = self.wav_norm(x)
            x = self.sinc_conv(x)
            x = F.relu(self.norm0(x)); x = self.pool0(x)
            x = F.relu(self.norm1(self.conv1(x))); x = self.pool1(x)
            x = F.relu(self.norm2(self.conv2(x))); x = self.pool2(x)
            x = x.transpose(1, 2)
            x, _ = self.lstm(x)
            x = F.leaky_relu(self.linear0(x))
            x = F.leaky_relu(self.linear1(x))
            x = self.classifier(x)
            x = torch.log_softmax(x, dim=-1)
            return x

    frozen = FrozenSegModel(model)
    frozen.eval()

    dummy = torch.randn(1, 1, 160000)
    print("  Tracing...")
    with torch.no_grad():
        traced = torch.jit.trace(frozen, dummy)

    print("  Converting to CoreML...")
    mlmodel = ct.convert(
        traced,
        inputs=[ct.TensorType(name="audio", shape=(1, 1, 160000))],
        minimum_deployment_target=ct.target.macOS14,
    )
    path = os.path.join(output_dir, "PyanoteSegmentation.mlpackage")
    mlmodel.save(path)
    print(f"  Saved: {path}")


def convert_embedding(hf_token: str, output_dir: str):
    import torch
    import coremltools as ct

    # Monkey-patch for speechbrain HF compatibility
    import huggingface_hub
    _orig = huggingface_hub.hf_hub_download
    def _patched(*a, **kw):
        kw.pop("use_auth_token", None)
        return _orig(*a, **kw)
    huggingface_hub.hf_hub_download = _patched

    # Download model first
    print("  Downloading ECAPA-TDNN model...")
    model_dir = huggingface_hub.snapshot_download(
        "speechbrain/spkrec-ecapa-voxceleb", token=hf_token
    )

    from speechbrain.inference.speaker import EncoderClassifier
    classifier = EncoderClassifier.from_hparams(
        source=model_dir, run_opts={"device": "cpu"}
    )

    class EmbWrapper(torch.nn.Module):
        def __init__(self, enc):
            super().__init__()
            self.mods = enc.mods

        def forward(self, audio):
            wav = audio.squeeze(1)
            feats = self.mods.compute_features(wav)
            lengths = torch.ones(1, device=audio.device)
            feats = self.mods.mean_var_norm(feats, lengths)
            emb = self.mods.embedding_model(feats)
            return emb.squeeze(1)

    wrapper = EmbWrapper(classifier)
    wrapper.eval()

    dummy = torch.randn(1, 1, 32000)
    print("  Tracing...")
    with torch.no_grad():
        traced = torch.jit.trace(wrapper, dummy)

    print("  Converting to CoreML...")
    mlmodel = ct.convert(
        traced,
        inputs=[ct.TensorType(
            name="audio",
            shape=ct.EnumeratedShapes(
                shapes=[[1, 1, 16000], [1, 1, 32000], [1, 1, 48000]],
                default=[1, 1, 32000],
            ),
        )],
        minimum_deployment_target=ct.target.macOS14,
    )
    path = os.path.join(output_dir, "SpeakerEmbedding.mlpackage")
    mlmodel.save(path)
    print(f"  Saved: {path}")


def main():
    parser = argparse.ArgumentParser(
        description="Convert diarization models to CoreML for STT Local"
    )
    parser.add_argument("--hf-token", required=True, help="HuggingFace access token")
    parser.add_argument("--output-dir", default=get_default_output_dir())
    parser.add_argument("--segmentation-only", action="store_true")
    parser.add_argument("--embedding-only", action="store_true")
    args = parser.parse_args()

    os.makedirs(args.output_dir, exist_ok=True)
    print(f"Output: {args.output_dir}\n")

    try:
        if not args.embedding_only:
            print("[1/2] Segmentation model")
            convert_segmentation(args.hf_token, args.output_dir)

        if not args.segmentation_only:
            print("[2/2] Speaker embedding model")
            convert_embedding(args.hf_token, args.output_dir)

        print("\nDone! Models saved. The app will detect them automatically.")
    except Exception as e:
        print(f"\nError: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
