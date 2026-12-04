CROSS_COMPILE ?=
CC := $(CROSS_COMPILE)gcc
CFLAGS_MODULE = -fno-pic

all:
	$(CC) $(CFLAGS) $(CFLAGS_MODULE) -o main main.c $(LDFLAGS)

clean:
	rm -f main