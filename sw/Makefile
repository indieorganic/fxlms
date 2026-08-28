CC ?= gcc
CFLAGS ?= -O2 -g
CFLAGS += -std=c11 -Wall -Wextra -Werror

.PHONY: all clean

all: phase2_dma_test

phase2_dma_test: phase2_dma_test.c
	$(CC) $(CFLAGS) -o $@ $<

clean:
	$(RM) phase2_dma_test
