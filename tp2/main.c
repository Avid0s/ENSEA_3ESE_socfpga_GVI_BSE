
/*la compilation sur kernel se fait sans ces libraries
#include <stdio.h>
#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <stdint.h>
#include <linux/io.h>
*/

#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/init.h>
#include <linux/io.h>
#include <linux/timer.h>
#include <linux/proc_fs.h>
#include <linux/uaccess.h>

MODULE_AUTHOR("GVI-BSE");
MODULE_DESCRIPTION("Clignotement de LED");
MODULE_LICENSE("GPL");

#define PORT_LED 0xff709000
#define GPIO_SIZE 0x1000
#define GPIO_DR_OFFSET  0x0
#define GPIO_DDR_OFFSET 0x4
#define PERIODE 500

static char *proc_name = "led_period";
module_param(proc_name, charp, 0444);
MODULE_PARM_DESC(proc_name, "Nom du fichier dans /proc");

static long period_ms = PERIODE;

static void __iomem *p;
static struct timer_list led_timer;
static struct proc_dir_entry *proc_entry;
static bool led_state = false;
static bool stopping;

static void led_timer_callback(struct timer_list *t) {
    u32 val;

    if (READ_ONCE(stopping) || !p)
        return;

    val= ioread32(p + GPIO_DR_OFFSET);
    led_state = !led_state;

    if (led_state)
        iowrite32(val | (1 << 24), p + GPIO_DR_OFFSET);
    else
        iowrite32(val & ~(1 << 24), p + GPIO_DR_OFFSET);

    // Relancer le timer dans 500 ms
    mod_timer(&led_timer, jiffies + msecs_to_jiffies(READ_ONCE(period_ms)));
}


//====================================================
//                       proc
//====================================================
static ssize_t led_proc_read(struct file *file, char __user *ubuf, size_t count, loff_t *ppos) {
    char buf[32];
    int len;

    /* Évite une boucle infinie lors d'un cat (indique EOF au 2e appel) */
    if (*ppos > 0)
        return 0;

    len = scnprintf(buf, sizeof(buf), "%ld\n", READ_ONCE(period_ms));
    if (copy_to_user(ubuf, buf, len))
        return -EFAULT;

    *ppos = len;
    return len;
}

static ssize_t led_proc_write(struct file *file, const char __user *ubuf, size_t count, loff_t *ppos) {
    char buf[32];
    long new_period;
    int ret;

    if (count >= sizeof(buf))
        return -EINVAL;

    if (copy_from_user(buf, ubuf, count))
        return -EFAULT;

    buf[count] = '\0'; /* Termine la chaîne (gère aussi le '\n' de echo) */

    ret = kstrtol(buf, 10, &new_period);
    if (ret < 0)
        return ret;

    if (new_period <= 0)
        return -EINVAL;

    WRITE_ONCE(period_ms, new_period);
    printk(KERN_INFO "Nouvelle periode : %ld ms\n", period_ms);

    return count;
}

static const struct proc_ops led_proc_ops = {
    .proc_read  = led_proc_read,
    .proc_write = led_proc_write,
};


//====================================================
//                     module
//====================================================

static int __init le_module_init(void) {
    printk(KERN_INFO "Module started!\n");

    u32 val;
    p = ioremap(PORT_LED, GPIO_SIZE);
    if (!p) {
        pr_err("Echec ioremap\n");
        return -ENOMEM;
    }

    proc_entry = proc_create(proc_name, 0666, NULL, &led_proc_ops);
    if (!proc_entry) {
        pr_err("Echec proc_create pour /proc/%s\n", proc_name);
        iounmap(p);
        return -ENOMEM;
    }

    val = ioread32(p + GPIO_DDR_OFFSET);
    iowrite32(val | (1 << 24), p + GPIO_DDR_OFFSET);

    WRITE_ONCE(stopping, false);
    timer_setup(&led_timer, led_timer_callback, 0);
    mod_timer(&led_timer, jiffies + msecs_to_jiffies(READ_ONCE(period_ms)));

    printk(KERN_INFO "Module charge : /proc/%s cree\n", proc_name);
    return 0;
}

static void __exit le_module_exit(void) {
    //p = 0;
    printk(KERN_ALERT "Exiting module\n");

    WRITE_ONCE(stopping, true);
    timer_delete_sync(&led_timer);
    if (proc_entry)
        proc_remove(proc_entry);

    if (p) {
        u32 val = ioread32(p + GPIO_DR_OFFSET);
        iowrite32(val & ~(1 << 24), p + GPIO_DR_OFFSET);
        iounmap(p);
        p = NULL;
    }
}

module_init(le_module_init);
module_exit(le_module_exit);

