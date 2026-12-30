# Priority model evaluation

Model 1.0.0. 12500 synthetic scenarios, 1875 held out for testing (split by scenario group).

The target is the baseline policy itself, so these figures measure how closely the network reproduces that policy. They say nothing about real-world humanitarian accuracy.

| Scorer | MAE | RMSE | R² |
|---|---|---|---|
| TFLite model | 0.1579 | 0.2198 | 0.999820 |
| Baseline formula (defines the target) | 0.0000 | 0.0000 | 1.000000 |

## Worst-case errors

| Target | Predicted | shortageSeverity | vulnerableUnmetNeed | requestUrgency | timeSinceDelivery | populationDemand | recentAdmissions | stockCoverage | outstandingRequestRatio |
|---|---|---|---|---|---|---|---|---|---|
| 21.48 | 20.22 | 0.24 | 0.04 | 0.00 | 1.00 | 0.20 | 0.24 | 0.76 | 0.72 |
| 20.20 | 18.98 | 0.23 | 0.00 | 0.00 | 1.00 | 0.23 | 0.05 | 0.77 | 0.71 |
| 80.30 | 79.29 | 0.89 | 0.74 | 1.00 | 0.12 | 0.95 | 0.02 | 0.11 | 0.21 |
| 20.00 | 19.03 | 0.00 | 0.00 | 0.00 | 1.00 | 1.00 | 0.44 | 1.00 | 0.33 |
| 11.47 | 12.41 | 0.00 | 0.00 | 0.50 | 0.15 | 0.00 | 0.00 | 0.00 | 0.00 |

## Monotonicity (500 test rows swept over 11 points)

| Feature | Steps that decreased by more than 0.1 | Largest decrease |
|---|---|---|
| shortageSeverity | 0 of 5000 | 0.0000 |
| vulnerableUnmetNeed | 0 of 5000 | 0.0000 |
| requestUrgency | 0 of 5000 | 0.0000 |
| timeSinceDelivery | 0 of 5000 | 0.0000 |
| populationDemand | 0 of 5000 | 0.0000 |

## Conversion and latency

The largest difference between Keras and TensorFlow Lite on the test split was 0.000018 points. On-device inference latency has not been measured; `mobile/integration_test/model_test.dart` prints it.
