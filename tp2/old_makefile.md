CROSS_COMPILE ?=
CC := $(CROSS_COMPILE)gcc

TARGET := main
REMOTE_HOST := 192.168.88.34
REMOTE_USER ?= root
REMOTE_PATH ?= ~/main

.PHONY: all deploy clean

CFLAGS_MODULE=-fno-pic

all: $(TARGET)
	
$(TARGET): main.c
	$(CC) $(CFLAGS) -o $@ $< $(LDFLAGS)

deploy: $(TARGET)
	@test -n "$(REMOTE_USER)" || { echo "Set REMOTE_USER, e.g. make deploy REMOTE_USER=your_user"; exit 1; }
	$(MAKE) -B -f $(firstword $(MAKEFILE_LIST)) $(TARGET)
	scp $(TARGET) $(REMOTE_USER)@$(REMOTE_HOST):$(REMOTE_PATH)

clean:
	rm -f $(TARGET)
