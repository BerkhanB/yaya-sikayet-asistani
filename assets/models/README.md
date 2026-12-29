# Plaka modelleri

İki model de telefonda çalışır (`lib/data/alpr/plate_recognition_mobile.dart`).

| Dosya | Kaynak ve özgün ad | Lisans |
|---|---|---|
| `plate_detector.onnx` | [open-image-models](https://github.com/ankandrew/open-image-models), `yolo-v9-t-384-license-plate-end2end` | GPL-3.0 kabul edilir: depo MIT, ama ağırlıklar GPL-3.0 lisanslı [YOLOv9](https://github.com/WongKinYiu/yolov9) koduyla eğitildi ve yazarı ağırlıklar için MIT'i [kesinleştirmiyor](https://github.com/ankandrew/fast-alpr/issues/30) |
| `plate_ocr.onnx` | [fast-plate-ocr](https://github.com/ankandrew/fast-plate-ocr), `cct-xs-v2-global-model` | MIT; yazarı modelleri de [kapsadığını yazıyor](https://github.com/ankandrew/fast-plate-ocr/issues/97) |

Telif: Copyright (c) ankandrew (iki depo), YOLOv9 yazarları. Dosyalar değiştirilmeden alındı. Uygulamada gösterilen lisans metinleri: `LICENSES.txt`.
