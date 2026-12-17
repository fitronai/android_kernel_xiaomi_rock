# SPDX-License-Identifier: GPL-2.0-only

zram-y	:=	zcomp.o zram_drv.o

zram-$(CONFIG_ZRAM_BACKEND_LZO)		+= backend_lzorle.o backend_lzo.o
zram-$(CONFIG_ZRAM_BACKEND_LZ4)		+= backend_lz4.o
zram-$(CONFIG_ZRAM_BACKEND_LZ4HC)	+= backend_lz4hc.o
zram-$(CONFIG_ZRAM_BACKEND_LZ4KD)	+= backend_lz4kd.o lz4kd_encode.o lz4kd_decode.o
CFLAGS_lz4kd_encode.o			+= -O3 -Wno-error -Wno-missing-prototypes -Wno-declaration-after-statement
CFLAGS_lz4kd_decode.o			+= -O3 -Wno-error -Wno-missing-prototypes -Wno-declaration-after-statement
CFLAGS_REMOVE_lz4kd_encode.o		+= -Werror
CFLAGS_REMOVE_lz4kd_decode.o		+= -Werror
zram-$(CONFIG_ZRAM_BACKEND_ZSTD)	+= backend_zstd.o
zram-$(CONFIG_ZRAM_BACKEND_DEFLATE)	+= backend_deflate.o
zram-$(CONFIG_ZRAM_BACKEND_842)		+= backend_842.o
zram-$(CONFIG_ZRAM_ANDROID_IOCTL)	+= zram_ioctl.o

obj-$(CONFIG_ZRAM)	+=	zram.o
