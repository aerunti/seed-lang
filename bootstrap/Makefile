CC ?= cc
CFLAGS ?= -std=c11 -O2 -Wall -Wextra -I.

SRCS = main.c common.c lexer.c parser.c values.c interp.c
OBJS = $(SRCS:.c=.o)

seed0: $(OBJS)
	$(CC) $(CFLAGS) -o $@ $(OBJS)

%.o: %.c seed0.h
	$(CC) $(CFLAGS) -c -o $@ $<

# Differential gate: seed0 against reviewed goldens (contract §9;
# tests/record_goldens.sh re-records them deliberately).
test: seed0
	sh ../tests/bootstrap/run_diff.sh

# Same gate under ASan+UBSan. Leak detection is off on purpose: one-time
# parse/global allocations are freed only at process exit. The peak-RSS probe
# is not run here: ASan
# metadata inflates RSS past any live-value threshold — run `make mem`
# against the release build instead.
san:
	$(MAKE) clean
	$(MAKE) seed0 CFLAGS="-std=c11 -g -O1 -Wall -Wextra -I. -fsanitize=address,undefined -fno-omit-frame-pointer"
	SEED0_BIN=$(CURDIR)/seed0 sh ../tests/bootstrap/run_diff.sh

# Peak-RSS probe: allocation-heavy loop must stay bounded and match the
# recorded golden value file.
mem: seed0
	sh ../tests/bootstrap/run_mem.sh

clean:
	rm -f seed0 $(OBJS)

.PHONY: clean test san mem
