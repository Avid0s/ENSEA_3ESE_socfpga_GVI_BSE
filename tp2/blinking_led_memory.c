#include <stdio.h>
#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <stdint.h>

#define PORT_LED 0xff709000

int main (void) {
    
    printf("Blinking LED from memory mapping test2\n");
    int fd = open("/dev/mem", O_RDWR);
    uint32_t * p = mmap(NULL, 4, PROT_WRITE|PROT_READ, MAP_SHARED, fd, PORT_LED);
    // | Null : addr demandée 
    // | 4 : nb de bits écrits (taille registre) 
    // | PROT_WRITE|PROT_READ : pour se donner les accès ecriture et lecture 
    // | MAP_SHARED : pour partager les acces et éviter les conflicts
    // | fd : fichier memoire à modifier
    // | PORT_LED : offset où on commence à écrire

    while(1){
        *p |= 1<<24;
        usleep(500000);

        *p &= ~(1<<24);
        usleep(500000);
    }

    return 0;
}