import numpy as np
import pandas as pd
import tensorflow as tf

from common import ASSETS, BUILD, DATASET, FEATURES, MODEL_VERSION, REPORT, baseline, load_split
from export_model import tflite_predict

INCREASING = ["shortageSeverity", "vulnerableUnmetNeed", "requestUrgency", "timeSinceDelivery", "populationDemand"]


def metrics(truth, predicted):
    error = predicted - truth
    r2 = 1 - np.sum(error**2) / np.sum((truth - truth.mean()) ** 2)
    return np.mean(np.abs(error)), np.sqrt(np.mean(error**2)), r2


def main():
    frame = pd.read_csv(DATASET)
    test_x, test_y = load_split(frame, "test")
    predicted = tflite_predict(ASSETS / "priority_model.tflite", test_x) * 100
    mae, rmse, r2 = metrics(test_y, predicted)
    base_mae, base_rmse, base_r2 = metrics(test_y, baseline(test_x))

    model = tf.keras.models.load_model(BUILD / "priority_model.keras")
    monotonic = []
    for name in INCREASING:
        index = FEATURES.index(name)
        sweeps = np.repeat(test_x[:500], 11, axis=0)
        sweeps[:, index] = np.tile(np.linspace(0, 1, 11, dtype=np.float32), 500)
        output = model.predict(sweeps, verbose=0).reshape(500, 11) * 100
        drops = np.diff(output, axis=1)
        monotonic.append((name, int((drops < -0.1).sum()), float(min(drops.min(), 0))))

    worst = np.argsort(np.abs(predicted - test_y))[::-1][:5]
    lines = [
        "# Priority model evaluation",
        "",
        f"Model {MODEL_VERSION}. {len(frame)} synthetic scenarios, {len(test_y)} held out for testing (split by scenario group).",
        "",
        "The target is the baseline policy itself, so these figures measure how closely the network reproduces that policy. "
        "They say nothing about real-world humanitarian accuracy.",
        "",
        "| Scorer | MAE | RMSE | R² |",
        "|---|---|---|---|",
        f"| TFLite model | {mae:.4f} | {rmse:.4f} | {r2:.6f} |",
        f"| Baseline formula (defines the target) | {base_mae:.4f} | {base_rmse:.4f} | {base_r2:.6f} |",
        "",
        "## Worst-case errors",
        "",
        "| Target | Predicted | " + " | ".join(FEATURES) + " |",
        "|" + "---|" * (len(FEATURES) + 2),
    ]
    lines += [
        f"| {test_y[i]:.2f} | {predicted[i]:.2f} | " + " | ".join(f"{v:.2f}" for v in test_x[i]) + " |"
        for i in worst
    ]
    lines += [
        "",
        "## Monotonicity (500 test rows swept over 11 points)",
        "",
        "| Feature | Steps that decreased by more than 0.1 | Largest decrease |",
        "|---|---|---|",
    ]
    lines += [f"| {name} | {count} of 5000 | {drop:.4f} |" for name, count, drop in monotonic]
    difference = np.abs(predicted - model.predict(test_x, verbose=0)[:, 0] * 100).max()
    lines += ["", "## Conversion", "", f"Largest difference between Keras and TensorFlow Lite on the test split: {difference:.6f} points.", "On-device latency is printed by `mobile/integration_test/model_test.dart`."]
    REPORT.write_text("\n".join(lines) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
