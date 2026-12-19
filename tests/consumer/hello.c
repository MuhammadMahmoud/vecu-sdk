/* vecu-hello: smallest target program, proves the cross toolchain works. */
#include <stdio.h>
#include "vecu/greet.h"

int main(void)
{
    puts(vecu_greet());
    return 0;
}
