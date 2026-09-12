CC ?= gcc
CFLAGS ?= -O2 -g
CFLAGS += -std=c11 -Wall -Wextra -Werror

.PHONY: all clean

all: phase2_dma_test phase2_dma_benchmark phase2_wav_dma_test phase3_replay_test phase4_closed_loop_test phase5_live_test phase5_synthetic_wav i2s_wav_tool

phase2_dma_test: phase2_dma_test.c
	$(CC) $(CFLAGS) -o $@ $<

phase2_dma_benchmark: phase2_dma_benchmark.c
	$(CC) $(CFLAGS) -o $@ $<

phase2_wav_dma_test: phase2_wav_dma_test.c
	$(CC) $(CFLAGS) -o $@ $<

phase3_replay_test: phase3_replay_test.c
	$(CC) $(CFLAGS) -o $@ $<

phase4_closed_loop_test: phase4_closed_loop_test.c
	$(CC) $(CFLAGS) -o $@ $<

phase5_live_test: phase5_live_test.c
	$(CC) $(CFLAGS) -o $@ $<

phase5_synthetic_wav: phase5_synthetic_wav.c
	$(CC) $(CFLAGS) -o $@ $<

i2s_wav_tool: i2s_wav_tool.c
	$(CC) $(CFLAGS) -o $@ $<

clean:
	$(RM) phase2_dma_test phase2_dma_benchmark phase2_wav_dma_test phase3_replay_test phase4_closed_loop_test phase5_live_test phase5_synthetic_wav i2s_wav_tool
