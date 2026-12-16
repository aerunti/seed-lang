#define _GNU_SOURCE
#include <elf.h>
#include <errno.h>
#include <inttypes.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ptrace.h>
#include <sys/types.h>
#include <sys/user.h>
#include <sys/wait.h>
#include <unistd.h>

typedef struct {
    uint64_t base, size, desk, region;
    uint64_t size_total;
    int poisoned;
    int dead;
    int heap;
} Allocation;

static Allocation allocations[262144];
static size_t count, probes[6];
static struct { uint64_t descriptor, kind; int expression; } owners[8192];
static size_t owner_count;
static pid_t child;
static FILE *report;
static struct user_regs_struct alloc_entry, release_entry;
static int allocating, resolving;
static uint64_t expected, before_hash;
static size_t release_id;
static struct { uint64_t base, size; int argument; } immortal[512];
static size_t immortal_count;
static struct { uint64_t descriptor, owner; } strings[262144];
static size_t string_count, string_heap, string_static, string_args, string_slices, string_empty;
static struct user_regs_struct string_entry;
static uint64_t string_owner, string_hash, slice_source;
static size_t string_id;
static int building_string;
static struct user_regs_struct move_entry;
static unsigned moving;
static size_t move_owner, move_id, move_descriptor_id, transfers[4], adoptions[4], empty_moves[4];
static uint64_t move_length, move_pointer, move_hash, move_pair;
static size_t payload_moves, poisoned_count;
static int poison_releases, release_pending, replacing_map;
static uint64_t map_target, map_source, map_temp, map_start, map_hash;
static struct user_regs_struct map_entry;
static size_t map_target_id, map_source_id, map_owner, map_words, map_heap, map_static;
static struct user_regs_struct scan_entry;
static int scan_active, scan_reset_seen, scan_only;
static uint64_t scan_mark, scan_region, scan_expected_cursor;
static size_t scan_resets, scan_declines_walk, scan_declines_region, scan_reused;

static void fail(const char *format, ...) {
    va_list ap;
    fputs("arena-reclaim: FAIL: ", report);
    va_start(ap, format);
    vfprintf(report, format, ap);
    va_end(ap);
    fputc('\n', report);
    fflush(report);
    if (child > 0) {
        kill(child, SIGKILL);
        waitpid(child, NULL, 0);
    }
    exit(1);
}

static uint64_t word(uint64_t address) {
    errno = 0;
    long value = ptrace(PTRACE_PEEKDATA, child, (void *)(uintptr_t)address, NULL);
    if (errno) fail("cannot read address 0x%" PRIx64, address);
    return (uint64_t)value;
}

static void poison_allocation(size_t id) {
    Allocation *a = &allocations[id];
    uint64_t start = a->base;
    if (a->heap) start += a->size > 8 ? 8 : a->size;
    uint64_t end = a->base + a->size;
    for (uint64_t address = start & ~UINT64_C(7); address < end; address += 8) {
        uint64_t value = word(address);
        for (unsigned byte = 0; byte < 8; ++byte) {
            if (address + byte < start || address + byte >= end) continue;
            uint64_t mask = UINT64_C(255) << (byte * 8);
            value = (value & ~mask) | (UINT64_C(165) << (byte * 8));
        }
        if (ptrace(PTRACE_POKEDATA, child, (void *)(uintptr_t)address,
                   (void *)(uintptr_t)value) < 0) fail("cannot poison released allocation");
    }
    a->poisoned = 1;
    poisoned_count++;
}

static uint64_t hash_bytes(uint64_t base, uint64_t size, uint64_t hash) {
    for (uint64_t i = 0; i < size; ++i) {
        uint64_t address = base + i;
        unsigned byte = (unsigned)(word(address & ~UINT64_C(7)) >> (8 * (address & 7))) & 255;
        hash = (hash ^ byte) * UINT64_C(1099511628211);
    }
    return hash;
}

static uint64_t snapshot(size_t id) {
    uint64_t hash = UINT64_C(14695981039346656037);
    size_t begin = id ? id - 1 : id;
    size_t end = id + 1 < count ? id + 1 : id;
    for (size_t i = begin; i <= end; ++i) {
        Allocation *a = &allocations[i];
        if (a->dead) continue;
        if (a->size <= 65536) hash = hash_bytes(a->base, a->size, hash);
        else {
            hash = hash_bytes(a->base, 64, hash);
            hash = hash_bytes(a->base + a->size - 64, 64, hash);
        }
    }
    return hash;
}

static size_t containing(uint64_t address) {
    for (size_t i = count; i > 0; --i) {
        Allocation *a = &allocations[i - 1];
        if (address >= a->base && address - a->base < a->size) return i - 1;
    }
    for (size_t i = count; i > 0; --i)
        if (!allocations[i - 1].size && allocations[i - 1].base == address) return i - 1;
    fail("descriptor refers to unrecorded/static address 0x%" PRIx64, address);
    return 0;
}

static uint64_t owned_pointer(uint64_t descriptor, uint64_t kind, int expression) {
    return word(kind == 4 ? descriptor : expression && kind == 1 ? descriptor + 8 : descriptor - 8);
}

static size_t backing_id(uint64_t pointer, uint64_t kind, uint64_t length) {
    if (!pointer) return SIZE_MAX;
    if (kind == 1 && !length) {
        for (size_t i = count; i > 0; --i)
            if (!allocations[i - 1].size && allocations[i - 1].base == pointer) return i - 1;
    }
    size_t id = containing(pointer);
    if (allocations[id].poisoned) fail("ownership reused a poisoned allocation id=%zu", id);
    return id;
}

static uint64_t move_snapshot(void) {
    uint64_t hash = UINT64_C(14695981039346656037);
    size_t first = move_id == SIZE_MAX ? move_descriptor_id : move_id;
    size_t begin = first ? first - 1 : first;
    size_t end = first + 1 < count ? first + 1 : first;
    for (size_t i = begin; i <= end; ++i) {
        if (i == move_descriptor_id) continue;
        Allocation *a = &allocations[i];
        if (a->dead) continue;
        if (a->size <= 65536) hash = hash_bytes(a->base, a->size, hash);
        else {
            hash = hash_bytes(a->base, 64, hash);
            hash = hash_bytes(a->base + a->size - 64, 64, hash);
        }
    }
    Allocation *descriptor = &allocations[move_descriptor_id];
    hash = hash_bytes(descriptor->base, move_pair - descriptor->base, hash);
    hash = hash_bytes(move_pair + 16, descriptor->base + descriptor->size - move_pair - 16, hash);
    return hash;
}

static void add_immortal(uint64_t base, uint64_t size, int argument) {
    if (immortal_count == sizeof immortal / sizeof immortal[0] || base + size < base)
        fail("invalid immortal range");
    immortal[immortal_count].base = base;
    immortal[immortal_count].size = size;
    immortal[immortal_count++].argument = argument;
}

static void load_immortal(const char *path, uint64_t stack) {
    FILE *image = fopen(path, "rb");
    Elf64_Ehdr h;
    if (!image || fread(&h, sizeof h, 1, image) != 1 ||
        memcmp(h.e_ident, ELFMAG, SELFMAG) || h.e_ident[EI_CLASS] != ELFCLASS64 ||
        h.e_type != ET_EXEC || h.e_phentsize != sizeof(Elf64_Phdr))
        fail("invalid native ELF");
    for (unsigned i = 0; i < h.e_phnum; ++i) {
        Elf64_Phdr p;
        if (fseek(image, (long)(h.e_phoff + i * sizeof p), SEEK_SET) ||
            fread(&p, sizeof p, 1, image) != 1) fail("cannot read ELF segments");
        if (p.p_type == PT_LOAD && (p.p_flags & PF_R)) add_immortal(p.p_vaddr, p.p_filesz, 0);
    }
    fclose(image);
    uint64_t argc = word(stack);
    if (argc > 256) fail("too many fixture arguments");
    for (uint64_t i = 0; i < argc; ++i) {
        uint64_t base = word(stack + 8 * (i + 1)), size = 0;
        while ((word((base + size) & ~UINT64_C(7)) >> (8 * ((base + size) & 7))) & 255) {
            if (++size > 131072) fail("unterminated fixture argument");
        }
        add_immortal(base, size, 1);
    }
}

static int immortal_range(uint64_t base, uint64_t size, int argument) {
    for (size_t i = 0; i < immortal_count; ++i)
        if ((argument < 0 || immortal[i].argument == argument) &&
            base >= immortal[i].base && base - immortal[i].base <= immortal[i].size &&
            size <= immortal[i].size - (base - immortal[i].base)) return 1;
    return 0;
}

static uint64_t known_string(uint64_t descriptor) {
    uint64_t owner = 0;
    size_t i = string_count;
    while (i && strings[i - 1].descriptor != descriptor) --i;
    if (i) owner = strings[i - 1].owner;
    else if (!immortal_range(descriptor, 24, 0)) fail("unrecorded string descriptor");
    if (word(descriptor + 16) != owner) fail("string owner changed after construction");
    if (!owner && !immortal_range(word(descriptor), word(descriptor + 8), -1))
        fail("string characters falsely classified immortal");
    return owner;
}

static uint64_t string_snapshot(size_t id) {
    Allocation *a = &allocations[id];
    uint64_t hash = hash_bytes(a->base, 16, UINT64_C(14695981039346656037));
    size_t begin = id ? id - 1 : id;
    size_t end = id + 1 < count ? id + 1 : id;
    for (size_t i = begin; i <= end; ++i) {
        if (i == id) continue;
        Allocation *neighbor = &allocations[i];
        if (neighbor->dead) continue;
        if (neighbor->size <= 65536) hash = hash_bytes(neighbor->base, neighbor->size, hash);
        else {
            hash = hash_bytes(neighbor->base, 64, hash);
            hash = hash_bytes(neighbor->base + neighbor->size - 64, 64, hash);
        }
    }
    return hash;
}

static uint64_t map_snapshot(void) {
    uint64_t hash = UINT64_C(14695981039346656037);
    for (size_t i = 0; i < count; ++i) {
        int near_source = i == map_source_id || i + 1 == map_source_id || i == map_source_id + 1;
        int near_target = map_target_id != SIZE_MAX &&
            (i == map_target_id || i + 1 == map_target_id || i == map_target_id + 1);
        if (!near_source && !near_target) continue;
        Allocation *a = &allocations[i];
        if (a->dead) continue;
        if (i == map_target_id) {
            hash = hash_bytes(a->base, map_start - a->base, hash);
            hash = hash_bytes(map_target + 16, a->base + a->size - map_target - 16, hash);
        } else if (a->size <= 65536) hash = hash_bytes(a->base, a->size, hash);
        else {
            hash = hash_bytes(a->base, 64, hash);
            hash = hash_bytes(a->base + a->size - 64, 64, hash);
        }
    }
    return hash;
}

static void event(unsigned kind, const struct user_regs_struct *r) {
    if (scan_active && kind != 19 && kind != 20)
        fail("unexpected event %u during scope scan walk", kind);
    if (kind == 1) {
        if (allocating || resolving) fail("nested allocation/probe event");
        allocating = 1;
        alloc_entry = *r;
    } else if (kind == 2) {
        if (!allocating) fail("allocation return without entry");
        if (count == sizeof allocations / sizeof allocations[0]) fail("allocation ledger full");
        if (r->rdi != alloc_entry.rdi || r->rsi != alloc_entry.rsi ||
            word(r->rsp) != alloc_entry.rdx || r->r8 != alloc_entry.r8 ||
            r->r9 != alloc_entry.r9 || r->r10 != alloc_entry.r10 ||
            r->r11 != alloc_entry.r11 || r->r12 != alloc_entry.r12 ||
            r->r13 != alloc_entry.r13 || r->r14 != alloc_entry.r14 ||
            r->r15 != alloc_entry.r15 || r->rbx != alloc_entry.rbx ||
            r->rbp != alloc_entry.rbp || r->rsp + 8 != alloc_entry.rsp)
            fail("allocator changed a preserved register");
        if (r->rax + r->rdi < r->rax) fail("allocation extent overflow");
        uint64_t end = word(r->rdx + 8);
        if (r->rax + r->rdi > end) fail("allocation exceeds desk region");
        // P4 S3: the payload sits behind a 16-byte header {size_total,state};
        // size_total = round16(request + 16), state is clear at birth. The
        // physical extent is what must never overlap a live allocation, and
        // exactly the ranges a scan reset released may be reused.
        uint64_t header = r->rax - 16;
        uint64_t size_total = word(header);
        if (size_total != ((r->rdi + 31) & ~(uint64_t)15))
            fail("allocation header size_total mismatch id=%zu request=%llu header=%llu",
                 count, r->rdi, size_total);
        if (word(header + 8) != 0)
            fail("allocation header state not clear at birth id=%zu", count);
        size_t reused = 0;
        for (size_t i = 0; i < count; ++i) {
            Allocation *a = &allocations[i];
            int overlap = header < a->base - 16 + a->size_total &&
                          a->base - 16 < header + size_total;
            if (a->dead) {
                if (overlap) reused++;
                continue;
            }
            if (overlap) fail("allocation overlaps a live allocation id=%zu old=%zu", count, i);
        }
        fprintf(report, "alloc id=%zu base=0x%llx size=%llu desk=0x%llx region=0x%llx reused=%zu\n",
                count, r->rax, r->rdi, r->rdx, (unsigned long long)end, reused);
        scan_reused += reused;
        allocations[count++] = (Allocation){r->rax, r->rdi, r->rdx, end, size_total, 0, 0, 0};
        allocating = 0;
    } else if (kind == 21) {
        if (!r->rax) fail("heap allocation returned null");
        uint64_t header = r->rax - 16;
        uint64_t raw = word(header);
        uint64_t tag = raw >> 56;
        if (tag) {
            if (allocating || resolving || building_string || moving || replacing_map)
                fail("nested heap allocation event");
            if (count == sizeof allocations / sizeof allocations[0]) fail("allocation ledger full");
            uint64_t stride = raw & UINT64_C(0x00ffffffffffffff);
            uint64_t request = r->rdi;
            if (stride < 32 || stride > 4112 || (stride & 15))
                fail("heap block header stride invalid tag=%llu stride=%llu",
                     (unsigned long long)tag, (unsigned long long)stride);
            if (request > stride - 16)
                fail("heap allocation request exceeds class payload");
            size_t reused = 0;
            for (size_t i = 0; i < count; ++i) {
                Allocation *a = &allocations[i];
                int overlap = header < a->base - 16 + a->size_total &&
                              a->base - 16 < header + stride;
                if (!overlap) continue;
                if (!a->dead) fail("heap allocation overlaps a live allocation id=%zu", i);
                reused++;
            }
            allocations[count++] = (Allocation){r->rax, request, 0, tag, stride, 0, 0, 1};
            (void)reused;
        }
    } else if (kind == 22) {
        uint64_t payload = r->rdi;
        if (payload) {
            uint64_t raw = word(payload - 16);
            if (raw >> 56) {
                size_t found = SIZE_MAX;
                for (size_t i = count; i > 0; --i) {
                    Allocation *a = &allocations[i - 1];
                    if (a->base == payload && !a->dead) { found = i - 1; break; }
                }
                if (found == SIZE_MAX)
                    fail("heap free of unrecorded block 0x%" PRIx64, payload);
                allocations[found].dead = 1;
            }
        }
    } else if (kind == 3) {
        if (allocating || resolving || release_pending || r->rsi < 1 || r->rsi > 5) fail("invalid release probe");
        resolving = 1;
        release_entry = *r;
        expected = 0;
        release_id = SIZE_MAX;
        uint64_t pointer = r->rsi == 5 ? 0 : word(r->rsi == 4 ? r->rdi : r->rdi - 8);
        if (pointer) {
            release_id = backing_id(pointer, r->rsi, word(r->rdi));
            expected = allocations[release_id].base;
            before_hash = snapshot(release_id);
        } else if (r->rsi == 4 || (r->rsi < 4 && word(r->rdi))) {
            fail("nonempty owned descriptor has no backing");
        }
    } else if (kind == 4) {
        if (!resolving) fail("resolver result without entry");
        if (r->rax != expected)
            fail("base mismatch kind=%llu id=%zu got=0x%llx expected=0x%" PRIx64,
                 r->rsi, release_id, r->rax, expected);
        if (r->rdi != release_entry.rdi || r->rsi != release_entry.rsi ||
            r->rcx != release_entry.rcx || r->rdx != release_entry.rdx ||
            r->r8 != release_entry.r8 || r->r9 != release_entry.r9 ||
            r->r10 != release_entry.r10 || r->r11 != release_entry.r11 ||
            r->rbx != release_entry.rbx || r->rbp != release_entry.rbp ||
            r->r12 != release_entry.r12 || r->r13 != release_entry.r13 ||
            r->r14 != release_entry.r14 || r->r15 != release_entry.r15 ||
            r->rsp + 8 != release_entry.rsp || word(r->rsp) != release_entry.rax)
            fail("resolver changed a preserved register");
        if (release_id != SIZE_MAX && snapshot(release_id) != before_hash)
            fail("resolver changed backing or adjacent allocation");
        fprintf(report, "release descriptor=0x%llx kind=%llu id=%zu base=0x%llx\n",
                r->rdi, r->rsi, release_id, r->rax);
        probes[r->rsi]++;
        if (r->rsi != 5) {
            size_t i = 0;
            while (i < owner_count && owners[i].descriptor != r->rdi) ++i;
            if (i == owner_count) fail("release has no matching owner: descriptor=0x%llx kind=%llu id=%zu", r->rdi, r->rsi, release_id);
            if (owners[i].kind != r->rsi) fail("release kind changed");
            owners[i] = owners[--owner_count];
        }
        resolving = 0;
        release_pending = r->rsi != 5;
    } else if (kind == 16) {
        if (replacing_map || allocating || resolving || release_pending || moving)
            fail("nested Map replacement");
        map_target = r->rdi;
        map_source = r->rsi;
        map_temp = r->rdx;
        map_source_id = containing(map_source);
        Allocation *source = &allocations[map_source_id];
        uint64_t length = word(map_source);
        if (length > 2048 || word(map_temp) != map_source || source->poisoned)
            fail("invalid Map replacement source");
        map_words = 2 * length + 2;
        map_start = map_target - 16 * length;
        if (map_source < 16 * length || map_source - 16 * length < source->base ||
            map_source + 16 > source->base + source->size)
            fail("Map source exceeds recorded allocation");
        map_target_id = SIZE_MAX;
        map_owner = SIZE_MAX;
        if (!immortal_range(map_start, 8 * map_words, 0)) {
            map_target_id = containing(map_target);
            Allocation *target = &allocations[map_target_id];
            if (map_start < target->base || map_target + 16 > target->base + target->size ||
                target->poisoned || map_target_id == map_source_id)
                fail("Map target exceeds recorded allocation or aliases source");
            for (size_t i = 0; i < owner_count; ++i)
                if (owners[i].kind == 4 && word(owners[i].descriptor) == map_target) map_owner = i;
            if (map_owner == SIZE_MAX) fail("Map replacement lost borrowed owner");
        }
        map_hash = map_snapshot();
        map_entry = *r;
        replacing_map = 1;
    } else if (kind == 17) {
        if (!replacing_map) fail("Map replacement completion without entry");
        if (r->rsp != map_entry.rsp + 8 || r->rbp != map_entry.rbp ||
            r->rbx != map_entry.rbx || r->r12 != map_entry.r12 || r->r13 != map_entry.r13 ||
            r->r14 != map_entry.r14 || r->r15 != map_entry.r15)
            fail("Map replacement changed a preserved register");
        if (word(map_temp)) fail("Map replacement temporary not invalidated");
        if (map_owner != SIZE_MAX && word(owners[map_owner].descriptor) != map_target)
            fail("Map replacement changed caller backing");
        for (size_t i = 0; i < map_words; ++i)
            if (word(map_target + 8 - 8 * i) != word(map_source + 8 - 8 * i))
                fail("Map replacement payload mismatch word=%zu", i);
        if (map_snapshot() != map_hash) fail("Map replacement changed adjacent payload");
        if (map_target_id == SIZE_MAX) map_static++; else map_heap++;
        replacing_map = 0;
    } else if (kind == 15) {
        if (!release_pending || r->rdi != release_entry.rdi || r->rsi != release_entry.rsi)
            fail("release completion has no matching probe");
        if (poison_releases && release_id != SIZE_MAX) poison_allocation(release_id);
        release_pending = 0;
    } else if (kind == 5) {
        if (r->rsi == 5) return;
        if (r->rsi < 1 || r->rsi > 4 || owner_count == sizeof owners / sizeof owners[0])
            fail("invalid ownership registration");
        uint64_t pointer = owned_pointer(r->rdi, r->rsi, 0);
        size_t id = backing_id(pointer, r->rsi, word(r->rdi));
        for (size_t i = 0; i < owner_count; ++i) {
            if (owners[i].descriptor == r->rdi) fail("descriptor held twice");
            uint64_t p = owned_pointer(owners[i].descriptor, owners[i].kind, owners[i].expression);
            if (id != SIZE_MAX && allocations[id].size && p &&
                backing_id(p, owners[i].kind, word(owners[i].descriptor)) == id)
                fail("shared exclusive backing id=%zu", id);
        }
        fprintf(report, "hold descriptor=0x%llx kind=%llu id=%zu\n", r->rdi, r->rsi, id);
        owners[owner_count].descriptor = r->rdi;
        owners[owner_count].kind = r->rsi;
        owners[owner_count++].expression = 0;
    } else if (kind == 7) {
        if (building_string || allocating || resolving) fail("nested string construction");
        string_id = containing(r->rax);
        if (allocations[string_id].base != r->rax || allocations[string_id].size != 40)
            fail("string descriptor allocation is not 40 bytes");
        uint64_t pointer = word(r->rax), length = word(r->rax + 8);
        string_owner = 0;
        if (slice_source) {
            string_owner = known_string(slice_source);
            uint64_t source = word(slice_source), size = word(slice_source + 8);
            if (pointer < source || pointer - source > size || length > size - (pointer - source))
                fail("slice escapes source string");
            string_slices++;
        } else {
            size_t i = string_id;
            while (i) {
                Allocation *a = &allocations[--i];
                if (pointer >= a->base && pointer - a->base <= a->size &&
                    length <= a->size - (pointer - a->base)) {
                    /* RC ABI: D[16] is the first-character pointer; the shared
                     * character refcount lives in the word below it. */
                    string_owner = pointer;
                    break;
                }
            }
            if (!string_owner && !immortal_range(pointer, length, -1))
                fail("string characters have no recorded allocation or immortal range");
        }
        if (!length) string_empty++;
        if (string_owner) string_heap++; else string_static++;
        if (ptrace(PTRACE_POKEDATA, child, (void *)(uintptr_t)(r->rax + 16),
                   (void *)(uintptr_t)UINT64_C(0xdededededededede)) < 0)
            fail("cannot poison string provenance slot");
        string_hash = string_snapshot(string_id);
        string_entry = *r;
        building_string = 1;
    } else if (kind == 8) {
        if (!building_string) fail("string construction end without entry");
        if (word(r->rax + 16) != string_owner)
            fail("string owner mismatch descriptor=0x%llx got=0x%" PRIx64 " expected=0x%" PRIx64,
                 r->rax, word(r->rax + 16), string_owner);
        struct user_regs_struct after = *r;
        after.rip = string_entry.rip;
        if (memcmp(&after, &string_entry, sizeof after)) fail("string owner store changed a register");
        if (string_snapshot(string_id) != string_hash) fail("string owner store changed adjacent payload");
        if (string_count == sizeof strings / sizeof strings[0]) fail("string ledger full");
        strings[string_count].descriptor = r->rax;
        strings[string_count++].owner = string_owner;
        fprintf(report, "string descriptor=0x%llx owner=0x%" PRIx64 " size=%" PRIu64 "\n",
                r->rax, string_owner, word(r->rax + 8));
        slice_source = 0;
        building_string = 0;
    } else if (kind == 9) {
        if (slice_source || building_string) fail("nested slice construction probe");
        known_string(r->r14);
        slice_source = r->r14;
    } else if (kind == 10) {
        known_string(r->rax);
        if (immortal_range(word(r->rax), word(r->rax + 8), 1)) string_args++;
    } else if (kind == 11 || kind == 13) {
        if (moving || allocating || resolving || (r->rsi != 1 && r->rsi != 3))
            fail("invalid ownership transfer entry");
        size_t i = 0;
        while (i < owner_count && owners[i].descriptor != r->rdi) ++i;
        if (i == owner_count || owners[i].kind != r->rsi ||
            (owners[i].expression != (kind == 13) && !(kind == 13 && r->rsi == 3)))
            fail("transfer has no matching source owner");
        for (size_t j = 0; j < owner_count; ++j)
            if (owners[j].descriptor == r->rdx) fail("transfer destination already owned");
        move_owner = i;
        move_length = word(r->rdi);
        move_pointer = owned_pointer(r->rdi, r->rsi, kind == 13);
        move_id = backing_id(move_pointer, r->rsi, move_length);
        if (move_length && move_id == SIZE_MAX) fail("transfer lost backing");
        if (move_id != SIZE_MAX && allocations[move_id].base != move_pointer)
            fail("transfer source is not allocation base");
        uint64_t heap = kind == 11 ? r->rdx : r->rdi;
        if (r->rsi == 3) heap -= 8;
        move_descriptor_id = containing(heap);
        Allocation *descriptor = &allocations[move_descriptor_id];
        if (heap - descriptor->base > descriptor->size || descriptor->size - (heap - descriptor->base) < 16)
            fail("transfer descriptor escapes recorded allocation");
        // A runtime-created List return (args()): the hold registered the
        // 16-byte return descriptor directly, so adoption follows the hold
        // without an intervening emit_return_transfer event.
        if (kind == 11 || owners[i].expression ||
            (kind == 13 && r->rsi == 3 && descriptor->base == heap &&
             descriptor->size == 16)) {
            if (descriptor->base != heap || descriptor->size != 16)
                fail("return descriptor is not recorded 16-byte allocation");
        } else if (r->rsi != 3 || descriptor->size < 24 || heap + 16 >= descriptor->base + descriptor->size) {
            fail("payload descriptor has no recorded enum tag");
        }
        move_pair = heap;
        move_hash = move_snapshot();
        move_entry = *r;
        moving = kind;
    } else if (kind == 12 || kind == 14) {
        if (moving + 1 != kind) fail("ownership transfer exit without entry");
        if (r->rdi != move_entry.rdi || r->rsi != move_entry.rsi || r->rdx != move_entry.rdx ||
            r->rax != move_entry.rax || r->rsp != move_entry.rsp || r->rbp != move_entry.rbp ||
            r->rbx != move_entry.rbx || r->r12 != move_entry.r12 || r->r13 != move_entry.r13 ||
            r->r14 != move_entry.r14 || r->r15 != move_entry.r15)
            fail("transfer changed a preserved register");
        if (word(r->rdi) || owned_pointer(r->rdi, r->rsi, kind == 14))
            fail("transfer source not invalidated");
        if (word(r->rdx) != move_length || owned_pointer(r->rdx, r->rsi, kind == 12) != move_pointer)
            fail("transfer destination changed backing or length");
        if (move_snapshot() != move_hash) fail("transfer changed backing or adjacent allocation");
        if (kind == 14 && !owners[move_owner].expression) payload_moves++;
        owners[move_owner].descriptor = r->rdx;
        owners[move_owner].expression = kind == 12;
        if (kind == 12) transfers[r->rsi]++; else adoptions[r->rsi]++;
        if (!move_length) empty_moves[r->rsi]++;
        fprintf(report, "transfer source=0x%llx destination=0x%llx kind=%llu id=%zu expression=%d\n",
                r->rdi, r->rdx, r->rsi, move_id, kind == 12);
        moving = 0;
    } else if (kind == 23) {
        // args() publishes its descriptor cache: a process-lifetime mmap of
        // n 40-byte immortal descriptors. Register it as static/immortal so
        // known_string accepts those descriptors and their argv pointers.
        if (!r->rdi || r->rsi < 40 || (r->rsi % 40) != 0)
            fail("invalid args descriptor cache registration");
        add_immortal(r->rdi, r->rsi, 0);
    } else if (kind == 18) {
        if (scan_active || allocating || resolving || release_pending || building_string ||
            slice_source || moving || replacing_map)
            fail("nested scope scan probe");
        scan_active = 1;
        scan_reset_seen = 0;
        scan_entry = *r;
        scan_mark = r->rdi;
        scan_region = r->rsi;
    } else if (kind == 20) {
        if (!scan_active) fail("scan reset without entry");
        if (scan_reset_seen) fail("scan reset twice in one walk");
        if (r->rdi != scan_mark) fail("scan reset cursor differs from the mark");
        if (word(r->r8) != r->r9) fail("scan reset did not publish the live-end cursor");
        uint64_t desk_end = word(r->r8 + 8);
        int same_region = word(r->r8 + 88) == scan_region;
        // The scan rewinds to the end of the topmost live block in the walked
        // segment (the mark itself when nothing survived), not necessarily to
        // the original mark.
        uint64_t segment_start = UINT64_MAX;
        uint64_t expected_cursor = same_region ? scan_mark : UINT64_MAX;
        for (size_t i = 0; i < count; ++i) {
            Allocation *a = &allocations[i];
            if (a->desk != r->r8 || a->region != desk_end) continue;
            uint64_t header = a->base - 16;
            if (header < segment_start) segment_start = header;
            if (a->dead || word(a->base - 8) == UINT64_MAX) continue;
            if (same_region && header < scan_mark) continue;
            uint64_t end = header + a->size_total;
            if (end > expected_cursor) expected_cursor = end;
        }
        if (!same_region && segment_start == UINT64_MAX)
            fail("scan reset in a region with no recorded allocations");
        if (r->r9 != expected_cursor)
            fail("scan reset cursor differs from the topmost live end (got=0x%llx want=0x%llx)",
                 r->r9, expected_cursor);
        size_t reclaimed = 0;
        for (size_t i = 0; i < count; ++i) {
            Allocation *a = &allocations[i];
            if (a->dead || a->desk != r->r8 || a->region != desk_end) continue;
            uint64_t header = a->base - 16;
            if (same_region && header < scan_mark) continue;
            if (header < r->r9) continue;
            if (word(a->base - 8) != UINT64_MAX)
                fail("scan reset reclaimed a live allocation id=%zu", i);
            a->dead = 1;
            reclaimed++;
        }
        for (size_t i = 0; i < count; ++i) {
            Allocation *a = &allocations[i];
            if (!a->dead && a->desk == r->r8 && a->region == desk_end &&
                (!same_region || a->base - 16 >= scan_mark) &&
                a->base - 16 >= r->r9)
                fail("scan reset left a live allocation above the mark id=%zu", i);
        }
        scan_reset_seen = 1;
        scan_expected_cursor = r->r9;
        scan_resets++;
        fprintf(report, "reset desk=0x%llx cursor=%llu reclaimed=%zu\n",
                r->r8, (unsigned long long)r->r9, reclaimed);
    } else if (kind == 19) {
        if (!scan_active) fail("scan completion without entry");
        if (r->rdi != scan_entry.rdi || r->rsi != scan_entry.rsi ||
            r->rbx != scan_entry.rbx || r->rbp != scan_entry.rbp ||
            r->r12 != scan_entry.r12 || r->r13 != scan_entry.r13 ||
            r->r14 != scan_entry.r14 || r->r15 != scan_entry.r15 ||
            r->rsp + 32 != scan_entry.rsp)
            fail("scope scan changed a preserved register");
        int known = 0;
        for (size_t i = 0; i < count; ++i)
            if (allocations[i].desk == r->r8) { known = 1; break; }
        if (!known && !scan_only &&
            !(scan_reset_seen && scan_expected_cursor == scan_mark))
            fail("scope scan ran on an unrecorded desk 0x%llx", r->r8);
        uint64_t cursor = word(r->r8);
        const char *result;
        if (scan_reset_seen) {
            if (cursor != scan_expected_cursor)
                fail("scan reset left the cursor off the live end");
            result = "reset";
        } else if (word(r->r8 + 88) != scan_region) {
            result = "decline_region";
            scan_declines_region++;
        } else {
            if (cursor < scan_mark) fail("scan declined with cursor below the mark");
            result = "decline_walk";
            scan_declines_walk++;
        }
        fprintf(report, "scan desk=0x%llx mark=0x%llx mark_region=%llu cursor=0x%llx result=%s\n",
                r->r8, (unsigned long long)scan_mark, (unsigned long long)scan_region,
                (unsigned long long)cursor, result);
        scan_active = 0;
    } else fail("unknown trace event %u", kind);
}

int main(int argc, char **argv) {
    if (argc < 3) return 2;
    const char *poison = getenv("ARENA_POISON_RELEASE");
    poison_releases = poison && !strcmp(poison, "1");
    if (getenv("ARENA_SCAN_ONLY")) scan_only = 1;
    report = fopen(argv[1], "w");
    if (!report) return 2;
    child = fork();
    if (child < 0) fail("fork failed");
    if (!child) {
        fclose(report);
        if (ptrace(PTRACE_TRACEME, 0, NULL, NULL) < 0) _exit(125);
        raise(SIGSTOP);
        execv(argv[2], argv + 2);
        _exit(126);
    }
    int status;
    if (waitpid(child, &status, 0) != child || !WIFSTOPPED(status)) fail("trace startup failed");
    if (ptrace(PTRACE_SETOPTIONS, child, NULL, (void *)(uintptr_t)PTRACE_O_EXITKILL) < 0)
        fail("ptrace options unavailable");
    int executed = 0;
    for (;;) {
        if (ptrace(PTRACE_CONT, child, NULL, NULL) < 0) fail("cannot resume child");
        if (waitpid(child, &status, 0) != child) fail("wait failed");
        if (WIFEXITED(status)) {
            child = 0;
            if (WEXITSTATUS(status) || allocating || resolving || release_pending ||
                building_string || slice_source || moving || replacing_map || scan_active ||
                owner_count || (!count && !scan_only))
                fail("child status=%d, incomplete or absent trace, owners=%zu", WEXITSTATUS(status), owner_count);
            fprintf(report, "allocations=%zu bytes=%zu buf=%zu list=%zu map=%zu file=%zu\n",
                    count, probes[1], probes[2], probes[3], probes[4], probes[5]);
            fprintf(report, "strings=%zu heap=%zu immortal=%zu args=%zu slices=%zu empty=%zu\n",
                    string_count, string_heap, string_static, string_args, string_slices, string_empty);
            fprintf(report, "moves bytes=%zu list=%zu adoptions_bytes=%zu adoptions_list=%zu empty_bytes=%zu empty_list=%zu\n",
                    transfers[1], transfers[3], adoptions[1], adoptions[3], empty_moves[1], empty_moves[3]);
            fprintf(report, "payload_transfers=%zu\n", payload_moves);
            fprintf(report, "poisoned=%zu\n", poisoned_count);
            fprintf(report, "map_replacements heap=%zu static=%zu\n", map_heap, map_static);
            fprintf(report, "scans resets=%zu decline_walk=%zu decline_region=%zu reused=%zu\n",
                    scan_resets, scan_declines_walk, scan_declines_region, scan_reused);
            fclose(report);
            return 0;
        }
        if (!WIFSTOPPED(status) || WSTOPSIG(status) != SIGTRAP)
            fail("child stopped/died with status=%d", status);
        struct user_regs_struct r;
        if (ptrace(PTRACE_GETREGS, child, NULL, &r) < 0) fail("cannot read registers");
        if (!executed) {
            load_immortal(argv[2], r.rsp);
            executed = 1;
            continue;
        }
        uint64_t marker = word(r.rip);
        unsigned char bytes[8];
        memcpy(bytes, &marker, sizeof bytes);
        if (bytes[0] != 0xeb || bytes[1] != 6 || memcmp(bytes + 2, "ARENA", 5))
            fail("unrecognized trap at 0x%llx", r.rip);
        event(bytes[7], &r);
    }
}
