#include <fcntl.h>
  #include <stdio.h>
  #include <sys/mman.h>
  #include <unistd.h>

  int main(void)
  {
      int fd = open("/dev/uio5", O_RDWR | O_SYNC);
      if (fd < 0) { perror("open"); return 1; }

      unsigned char *p = mmap(NULL, 0x01000000,
                          PROT_READ | PROT_WRITE,
                          MAP_SHARED, fd, 0);

      //unsigned char *p = mmap(NULL, 0x1000,
      //                        PROT_READ | PROT_WRITE,
      //
      //                  MAP_SHARED, fd, 0);

      if (p == MAP_FAILED) { perror("mmap"); return 1; }

      p[0x800000] = 0x5a;
      printf("destination half accessible: %02x\n", p[0x800000]);


      //printf("before: %02x\n", p[0]);
      p[0x800000] = 0x6b;
      printf("after:  %02x\n", p[0x800000]);

      munmap(p, 0x1000000);
      close(fd);
      return 0;
  }

