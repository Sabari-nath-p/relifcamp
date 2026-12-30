import numpy as np
import pandas as pd

from common import DATASET, FEATURES, SEED, baseline

GROUPS = 2500
SCENARIOS_PER_GROUP = 5


def camp_item_scenario(rng, population, kind):
    daily = rng.uniform(0.05, 0.8)
    days = int(rng.integers(1, 15))
    gross = population * daily * days
    if kind == "full_stock":
        coverage = 1.0
    elif kind == "severe_shortage":
        coverage = rng.uniform(0.0, 0.1)
    else:
        coverage = rng.beta(1.2, 1.8)
    available = gross * coverage
    net = max(gross - available, 0.0)
    vulnerable = rng.binomial(population, rng.beta(2, 5)) if population else 0
    urgency = rng.choice([0.0, 0.5, 1.0], p=[0.55, 0.28, 0.17])
    hours = rng.uniform(0, 120)
    admissions = rng.binomial(population, rng.beta(1, 9)) if population else 0
    requested = rng.uniform(0, 1.3) * gross

    if gross == 0:
        shortage = stock = outstanding = 0.0
        unmet_vulnerable = 0.0
    else:
        shortage = net / gross
        stock = min(available / gross, 1.0)
        outstanding = min(requested / gross, 1.0)
        unmet_vulnerable = vulnerable / population if net > 0 else 0.0

    return [
        shortage,
        unmet_vulnerable,
        urgency,
        min(hours / 72, 1.0),
        min(population / 500, 1.0),
        min(admissions / max(population, 1), 1.0),
        stock,
        outstanding,
    ]


def main():
    rng = np.random.default_rng(SEED)
    splits = rng.permutation(
        ["train"] * int(GROUPS * 0.70)
        + ["validation"] * int(GROUPS * 0.15)
        + ["test"] * (GROUPS - int(GROUPS * 0.70) - int(GROUPS * 0.15))
    )
    rows = []
    for group in range(GROUPS):
        base_population = int(rng.integers(1, 800))
        for index in range(SCENARIOS_PER_GROUP):
            kind = rng.choice(
                ["normal", "empty", "full_stock", "severe_shortage"],
                p=[0.76, 0.05, 0.07, 0.12],
            )
            population = 0 if kind == "empty" else max(1, int(base_population * rng.uniform(0.8, 1.2)))
            rows.append([group, splits[group], kind, *camp_item_scenario(rng, population, kind)])

    frame = pd.DataFrame(rows, columns=["group", "split", "kind", *FEATURES])
    frame[FEATURES] = frame[FEATURES].clip(0, 1).round(6)
    frame["target"] = baseline(frame[FEATURES].to_numpy()).round(4)
    DATASET.parent.mkdir(parents=True, exist_ok=True)
    frame.to_csv(DATASET, index=False)
    print(f"Wrote {len(frame)} scenarios to {DATASET}")


if __name__ == "__main__":
    main()
