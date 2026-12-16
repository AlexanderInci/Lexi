# Tredjepartskomponenter

Lexi är licensierad under GPL-3.0 (se `LICENSE`). Appen bygger på följande komponenter, som har egna licenser.

## Inbyggt i appen

| Komponent | Används till | Licens |
|---|---|---|
| [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) v1.13.8 | Kör Piper-rösten lokalt | Apache-2.0 |
| [ONNX Runtime](https://github.com/microsoft/onnxruntime) (i sherpa-onnx) | Kör röstmodellen | MIT |
| [espeak-ng](https://github.com/espeak-ng/espeak-ng) (i sherpa-onnx) | Uttal av svensk text | GPL-3.0 |
| [piper-phonemize](https://github.com/rhasspy/piper-phonemize) (i sherpa-onnx) | Uttal av svensk text | MIT |
| [MLX Swift](https://github.com/ml-explore/mlx-swift), [MLX Swift LM](https://github.com/ml-explore/mlx-swift-lm) | Öppna språkmodeller lokalt | MIT |
| [swift-transformers](https://github.com/huggingface/swift-transformers), [swift-huggingface](https://github.com/huggingface/swift-huggingface) | Tokenisering och modellnedladdning | Apache-2.0 |
| swift-collections, swift-numerics, swift-crypto, swift-asn1, swift-jinja, swift-syntax | Hjälpbibliotek | Apache-2.0 |
| yyjson, EventSource | Hjälpbibliotek | MIT |

## Rösten

Rösten **Alma** (`sv_SE-alma-medium`) av yeagersthlm, licensierad under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/):
<https://huggingface.co/yeagersthlm/piper-voice-sv-alma>. Tränad på NST Swedish TTS Dataset
(Språkbanken, Nasjonalbiblioteket). Paketerad för sherpa-onnx av k2-fsa.

Övriga röster (Piper, paketerade av sherpa-onnx):

| Röst | Språk | Licens för data |
|---|---|---|
| **NST** (`sv_SE-nst-medium`), manlig | svenska | CC0 (NST Swedish TTS Dataset) |
| **LJSpeech** (`en_US-ljspeech-medium`), kvinnlig | engelska | Public domain |
| **Joe** (`en_US-joe-medium`), manlig | engelska | CC0 |

De engelska rösterna hämtar appen själv första gången engelska väljs.

Röstmotorn och rösten ligger inte i git, utan hämtas av `scripts/fetch-deps.sh` från sherpa-onnx releaser.

## Röstigenkänning

Modellen **CAM++** (`3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx`) från
[3D-Speaker](https://github.com/modelscope/3D-Speaker), Apache-2.0, paketerad av sherpa-onnx.
Lexi hämtar den första gången (cirka 30 MB) för att känna igen användarens röst.

## Kursplaner

Kursplanerna för grundskolan (Lgr22) hämtas från Skolverkets öppna data,
[Syllabus API](https://api.skolverket.se/syllabus/swagger-ui/index.html). Kursplanerna är föreskrifter
(SKOLFS) och därmed fria att återge enligt 9 § upphovsrättslagen. Lexi anger Skolverket som källa när hon
använder dem. Bara de offentliga kursplanerna hämtas: inget om användaren eller eleven skickas till Skolverket.
