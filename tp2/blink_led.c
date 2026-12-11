#include <stdio.h>
#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>

#define LED_PATH "/sys/class/leds/hps_led0/brightness"

int main (void) {
    
    printf("Blinking LED from editing file\n");
    int fd = open(LED_PATH, O_WRONLY);
    while(1){
        write(fd, "1", 1);
        usleep(50000);
        write(fd, "0", 1);   
        usleep(50000);
    }

    return 0;
}