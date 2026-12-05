/*
 * log.h - UART log macros: "INFO [oscope_self_test::<function>] msg" (also WARN / ERROR).
 * xil_printf: no floats; format numbers with fmt.h first and print them with %s.
 */
#ifndef LOG_H
#define LOG_H

#include "xil_printf.h"
#include "app_config.h"

#define INFO(fmt, ...)  xil_printf("INFO [" APP_NAME "::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)
#define WARN(fmt, ...)  xil_printf("WARN [" APP_NAME "::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)
#define ERROR(fmt, ...) xil_printf("ERROR [" APP_NAME "::%s] " fmt "\r\n", __func__, ##__VA_ARGS__)

#endif /* LOG_H */
