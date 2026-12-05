/*
 * calib.h - codes-to-volts conversion. THE ONLY place that maps ADC codes to volts.
 *
 * User decision (2026-11-30): for the test source, 512 codes peak-to-peak (half of the 10-bit
 * full scale) represent 2 Vpp, i.e. 1 V = 256 codes. Replace with a per-range calibration
 * (AFE gain/attenuation, VREF error, offset) once the analog path is measured.
 */
#ifndef CALIB_H
#define CALIB_H

/* Volts per 10-bit ADC code (code = sample word >> 6). */
#define CAL_VOLTS_PER_CODE  (2.0f / 512.0f)

#endif /* CALIB_H */
