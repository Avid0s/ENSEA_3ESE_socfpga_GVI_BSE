obj-m := le_module.o
# If your C file is still named main.c instead of le_module.c, uncomment the line below:
le_module-objs := main.o

KERNEL_SOURCE := /home/avidos/ENSEA_3ESE_socfpga_GVI_BSE/emb/linux-socfpga
CROSS_COMPILE := /home/avidos/ENSEA_3ESE_socfpga_GVI_BSE/emb/arm-gnu-toolchain-15.2.rel1-x86_64-arm-none-linux-gnueabihf/bin/arm-none-linux-gnueabihf-

CFLAGS_MODULE := -fno-pic

all:
	$(MAKE) -C $(KERNEL_SOURCE) M=$(PWD) ARCH=arm CROSS_COMPILE=$(CROSS_COMPILE) modules

clean:
	$(MAKE) -C $(KERNEL_SOURCE) M=$(PWD) ARCH=arm CROSS_COMPILE=$(CROSS_COMPILE) clean

install:
	$(MAKE) -C $(KERNEL_SOURCE) M=$(PWD) ARCH=arm CROSS_COMPILE=$(CROSS_COMPILE) INSTALL_MOD_PATH=$(PWD)/rootfs modules_install