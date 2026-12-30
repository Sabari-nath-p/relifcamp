import pandas as pd
import tensorflow as tf

from common import BUILD, DATASET, FEATURES, SEED, load_split


def main():
    tf.keras.utils.set_random_seed(SEED)
    tf.config.experimental.enable_op_determinism()
    frame = pd.read_csv(DATASET)
    train_x, train_y = load_split(frame, "train")
    validation_x, validation_y = load_split(frame, "validation")

    model = tf.keras.Sequential([
        tf.keras.layers.Input(shape=(len(FEATURES),)),
        tf.keras.layers.Dense(32, activation="relu"),
        tf.keras.layers.Dense(16, activation="relu"),
        tf.keras.layers.Dense(1, activation="sigmoid"),
    ])
    model.compile(optimizer=tf.keras.optimizers.Adam(0.005), loss="mse")
    history = model.fit(
        train_x,
        train_y / 100,
        validation_data=(validation_x, validation_y / 100),
        epochs=200,
        batch_size=64,
        verbose=0,
        callbacks=[tf.keras.callbacks.EarlyStopping(monitor="val_loss", patience=15, restore_best_weights=True)],
    )
    BUILD.mkdir(exist_ok=True)
    model.save(BUILD / "priority_model.keras")
    print(f"Trained {len(history.history['loss'])} epochs, best val_loss {min(history.history['val_loss']):.8f}")


if __name__ == "__main__":
    main()
