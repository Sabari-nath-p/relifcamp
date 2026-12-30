import json

import numpy as np
import pandas as pd
import tensorflow as tf

from common import ASSETS, BUILD, DATASET, FEATURES, MODEL_VERSION, POLICY_WEIGHTS, SEED, load_split


def tflite_predict(path, inputs):
    interpreter = tf.lite.Interpreter(model_path=str(path))
    interpreter.allocate_tensors()
    input_index = interpreter.get_input_details()[0]["index"]
    output_index = interpreter.get_output_details()[0]["index"]
    outputs = []
    for row in inputs:
        interpreter.set_tensor(input_index, row.reshape(1, -1))
        interpreter.invoke()
        outputs.append(interpreter.get_tensor(output_index)[0, 0])
    return np.array(outputs)


def main():
    model = tf.keras.models.load_model(BUILD / "priority_model.keras")
    converter = tf.lite.TFLiteConverter.from_keras_model(model)
    ASSETS.mkdir(parents=True, exist_ok=True)
    path = ASSETS / "priority_model.tflite"
    path.write_bytes(converter.convert())

    test_x, _ = load_split(pd.read_csv(DATASET), "test")
    difference = np.abs(tflite_predict(path, test_x) - model.predict(test_x, verbose=0)[:, 0]).max() * 100
    if difference > 0.01:
        raise SystemExit(f"Converted model differs from Keras by {difference:.5f} points")

    samples = test_x[:5]
    metadata = {
        "version": MODEL_VERSION,
        "featureOrder": FEATURES,
        "normalization": {
            "shortageSeverity": "unmet eligible demand / total eligible demand",
            "vulnerableUnmetNeed": "people with documented unmet special requirements / population",
            "requestUrgency": "normal=0, high=0.5, critical=1",
            "timeSinceDelivery": "min(hours / 72, 1)",
            "populationDemand": "min(population / 500, 1)",
            "recentAdmissions": "min(admissions in 24h / max(population, 1), 1)",
            "stockCoverage": "min(available eligible stock / total eligible demand, 1)",
            "outstandingRequestRatio": "min(unfulfilled requested quantity / total eligible demand, 1)",
        },
        "inputShape": [1, len(FEATURES)],
        "outputShape": [1, 1],
        "dataType": "float32",
        "outputScale": 100,
        "policyWeights": POLICY_WEIGHTS,
        "missingDeliveryHours": 72,
        "training": {
            "seed": SEED,
            "data": "synthetic surrogate of the baseline policy; not evidence of real-world accuracy",
        },
        "verificationSamples": [
            {"input": [round(float(v), 6) for v in row], "output": round(float(out) * 100, 4)}
            for row, out in zip(samples, tflite_predict(path, samples))
        ],
    }
    (ASSETS / "model_metadata.json").write_text(json.dumps(metadata, indent=2) + "\n")
    print(f"Exported {path.stat().st_size} bytes; max Keras/TFLite difference {difference:.6f} points")


if __name__ == "__main__":
    main()
