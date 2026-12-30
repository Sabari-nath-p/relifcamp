from pathlib import Path

import numpy as np

SEED = 20260101
MODEL_VERSION = "1.0.0"
FEATURES = [
    "shortageSeverity",
    "vulnerableUnmetNeed",
    "requestUrgency",
    "timeSinceDelivery",
    "populationDemand",
    "recentAdmissions",
    "stockCoverage",
    "outstandingRequestRatio",
]
POLICY_WEIGHTS = {
    "shortageSeverity": 0.35,
    "vulnerableUnmetNeed": 0.25,
    "requestUrgency": 0.20,
    "timeSinceDelivery": 0.10,
    "populationDemand": 0.10,
}

ROOT = Path(__file__).resolve().parents[1]
DATASET = ROOT / "datasets" / "scenarios.csv"
BUILD = ROOT / "build"
ASSETS = ROOT.parent / "mobile" / "assets" / "models"
REPORT = ROOT / "evaluation_report.md"


def baseline(features):
    weights = np.array([POLICY_WEIGHTS.get(name, 0.0) for name in FEATURES])
    return np.clip(100.0 * features @ weights, 0.0, 100.0)


def load_split(frame, split):
    part = frame[frame["split"] == split]
    return (
        part[FEATURES].to_numpy(np.float32),
        part["target"].to_numpy(np.float32),
    )
