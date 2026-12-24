# BAYAN Check

A small iPhone app that measures whether a speech model fits on a phone. It loads
the Parakeet speech model and a Romanian voice, shows the memory and time they
take, says which of Apple's own speech and translation engines cover English,
Romanian and Russian, and can read back six seconds of your speech. Recordings
stay on the phone. The first run downloads about 670 MB.

Every change is built by GitHub into an unsigned `BAYAN-Check.ipa`, found under
**Actions**, in the latest run's **Artifacts**. Installing it needs a tool that
signs it with your own Apple ID, such as [iloader](https://iloader.app). It needs
iOS 17 or later.

## Credits

- Speech model: [Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) by NVIDIA, CC-BY-4.0, converted for sherpa-onnx.
- Speech engine: [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx), Apache-2.0.
- Voice: the Romanian "mihai" voice of [Piper](https://github.com/rhasspy/piper), with pronunciation by [eSpeak NG](https://github.com/espeak-ng/espeak-ng), GPL-3.0.
- The recordings in `recordings/` are computer-made voices, not people.
