import time
import sys
from pathlib import Path

import RPi.GPIO as GPIO
from hx711 import HX711

sys.path.append(str(Path(__file__).resolve().parent / "pi" / "server"))
import config


# BCM GPIO pin numbers. Update these to match how each HX711 is wired.
# Each load cell should have its own HX711 board so each sensor can be read
# separately. Do not wire all three load cells into one HX711 if you need
# individual values.
LOAD_CELLS = config.LOAD_CELLS

READINGS_TO_AVERAGE = 5
READ_INTERVAL_SECONDS = 1


def build_load_cells():
    cells = {}

    for name, pins in LOAD_CELLS.items():
        hx = HX711(dout_pin=pins["dout_pin"], pd_sck_pin=pins["pd_sck_pin"])
        hx.set_reading_format("MSB", "MSB")
        hx.reset()
        cells[name] = hx

    return cells


def tare_all(cells):
    print("Taring all load cells. Keep all sensors empty...")

    for name, hx in cells.items():
        hx.tare()
        print(f"{name}: tare complete")

    print("All tare complete. Place weight on the sensors.")


def read_all(cells):
    readings = {}

    for name, hx in cells.items():
        readings[name] = hx.get_weight(READINGS_TO_AVERAGE)
        hx.power_down()
        hx.power_up()

    return readings


def print_readings(readings):
    total = sum(readings.values())
    separate_values = " | ".join(
        f"{name}: {value:.2f}" for name, value in readings.items()
    )
    print(f"{separate_values} | total: {total:.2f}")


def main():
    GPIO.setmode(GPIO.BCM)
    cells = build_load_cells()
    tare_all(cells)

    try:
        while True:
            readings = read_all(cells)
            print_readings(readings)
            time.sleep(READ_INTERVAL_SECONDS)
    except KeyboardInterrupt:
        print("Cleaning up...")
    finally:
        GPIO.cleanup()


if __name__ == "__main__":
    main()
