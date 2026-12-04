#include <stdio.h>
#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <stdint.h>

//ça marche pas ici vvvv
#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/init.h>

MODULE_AUTHOR("GVI-BSE");
MODULE_DESCRIPTION("Clignotement de LED");
MODULE_SUPPORTED_DEVICE("Tous");
MODULE_LICENSE("GPL");

#define PORT_LED 0xff709000

static int __init le_module_init(void) {
    printk(KERN_INFO "Module started!\n");
    //ça va surement pas marcher ici non plus vvvv
    int * p = ioremap(PORT_LED, 1)
    p = 1;
    return 0;
}

static void __exit le_module_exit(void) {
    p = 0;
    printk(KERN_ALERT "Exiting module\n");
}

module_init(le_module_init);
module_exit(le_module_exit);


/*
int main (void) {

    printf("Blinking LED from memory mapping test3\n");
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
*/