import time
import sys
from pathlib import Path

import RPi.GPIO as GPIO
from hx711 import HX711

sys.path.append(str(Path(__file__).resolve().parent / "pi" / "server"))
import config

BUTTON_PIN = 17

GPIO.setwarnings(False)
GPIO.setmode(GPIO.BCM)
GPIO.setup(BUTTON_PIN, GPIO.IN, pull_up_down=GPIO.PUD_UP)

def tare(hx, samples=10):
    time.sleep(0.25)
    values = []
    for _ in range(samples):
        values.append(hx.get_raw_data()[0])
        time.sleep(0.1)
    baseline = sum(values) / len(values)
    return baseline

cells = {}
baselines = {}
for name, pins in config.LOAD_CELLS.items():
    hx = HX711(dout_pin=pins["dout_pin"], pd_sck_pin=pins["pd_sck_pin"])
    hx.reset()
    cells[name] = hx

print("Waiting for tare")
for name, hx in cells.items():
    baselines[name] = tare(hx)
print("Ready")


try:
    while True:
        if GPIO.input(BUTTON_PIN) == GPIO.LOW:
            for name, hx in cells.items():
                baselines[name] = tare(hx)

            time.sleep(0.25)

        grams = {}
        for name, hx in cells.items():
            raw = hx.get_raw_data()[0] - baselines[name]
            pounds = raw / config.WEIGHT_SCALE
            sign = config.LOAD_CELL_SIGNS.get(name, 1)
            value = sign * pounds * 453.59237
            if value < config.WEIGHT_ZERO_THRESHOLD_GRAMS:
                value = 0.0
            grams[name] = value

        total_g = sum(grams.values())
        total_lb = total_g / 453.59237
        print(f"Total LB: {total_lb:.2f} lbs")
        print(f"Total G: {total_g:.1f} g")
        for name, value in grams.items():
            pct = 100 * value / total_g if abs(total_g) > 0.001 else 0
            print(f"{name}: {value:.1f} g ({pct:.1f}%)")

        time.sleep(0.3)

except KeyboardInterrupt:
    print("Stopped")
    GPIO.cleanup()
