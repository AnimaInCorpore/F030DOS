#include <qemu-plugin.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

QEMU_PLUGIN_EXPORT int qemu_plugin_version = QEMU_PLUGIN_VERSION;

enum { CALL = 0x804517b0, ENTER = 0x8042e3f0, RETURN = 0x804517b5,
       GATE = 0x804517d6, VIDEO_CALL = 0x804518f4, PRESENT = 0x804518f9 };
enum { INIT = 1, BEFORE_GATE, UPDATE, VIDEO, FINISHED };
enum { STORE = 256, LIMIT = 15000000 };

struct event {
    uint32_t phase, pc, addr, flags;
    uint64_t value;
};
static FILE *file;
static uint32_t phase, count;

static void event(uint32_t pc, uint32_t addr, uint32_t flags, uint64_t value)
{
    const struct event row = {phase, pc, addr, flags, value};
    if (fwrite(&row, sizeof row, 1, file) != 1) {
        fprintf(stderr, "initializer trace write failed\n");
        phase = FINISHED;
    }
}

static void mark(unsigned int cpu, void *data)
{
    if (cpu != 0 || phase == FINISHED) return;
    uint32_t pc = (uintptr_t)data;
    if (pc == CALL && phase == 0) phase = INIT;
    if (phase == 0) return;
    if (pc == RETURN && phase == INIT) phase = BEFORE_GATE;
    if (pc == GATE && phase == BEFORE_GATE) phase = UPDATE;
    if (pc == VIDEO_CALL && phase == UPDATE) phase = VIDEO;
    if (pc == PRESENT) phase = FINISHED;
    event(pc, 0, 0, 0);
}

static void memory(unsigned int cpu, qemu_plugin_meminfo_t info, uint64_t addr, void *data)
{
    if (cpu != 0 || phase == 0 || phase == FINISHED) return;
    if (++count == LIMIT) {
        phase = FINISHED;
        event(0, 0, 0, 0);
        return;
    }
    const qemu_plugin_mem_value mem = qemu_plugin_mem_get_value(info);
    uint64_t value = 0;
    switch (mem.type) {
    case QEMU_PLUGIN_MEM_VALUE_U8: value = mem.data.u8; break;
    case QEMU_PLUGIN_MEM_VALUE_U16: value = mem.data.u16; break;
    case QEMU_PLUGIN_MEM_VALUE_U32: value = mem.data.u32; break;
    case QEMU_PLUGIN_MEM_VALUE_U64: value = mem.data.u64; break;
    case QEMU_PLUGIN_MEM_VALUE_U128: value = mem.data.u128.low; break;
    }
    event((uintptr_t)data, (uint32_t)addr,
          (1u << qemu_plugin_mem_size_shift(info)) | (qemu_plugin_mem_is_store(info) ? STORE : 0), value);
}

static void translate(struct qemu_plugin_tb *tb, void *data)
{
    (void)data;
    for (size_t i = 0; i < qemu_plugin_tb_n_insns(tb); ++i) {
        struct qemu_plugin_insn *insn = qemu_plugin_tb_get_insn(tb, i);
        const uint64_t pc = qemu_plugin_insn_vaddr(insn);
        if (pc == CALL || pc == ENTER || pc == RETURN || pc == GATE || pc == VIDEO_CALL || pc == PRESENT)
            qemu_plugin_register_vcpu_insn_exec_cb(insn, mark, QEMU_PLUGIN_CB_NO_REGS, (void *)(uintptr_t)pc);
        qemu_plugin_register_vcpu_mem_cb(insn, memory, QEMU_PLUGIN_CB_NO_REGS,
                                       QEMU_PLUGIN_MEM_RW, (void *)(uintptr_t)pc);
    }
}

static void finish(void *data)
{
    (void)data;
    fclose(file);
}

QEMU_PLUGIN_EXPORT int qemu_plugin_install(qemu_plugin_id_t id,
                                           const qemu_info_t *info, int argc, char **argv)
{
    (void)info;
    if (argc != 1 || strncmp(argv[0], "out=", 4) != 0) return -1;
    file = fopen(argv[0] + 4, "wb");
    if (!file) return -1;
    setvbuf(file, NULL, _IOFBF, 1u << 20);
    qemu_plugin_register_vcpu_tb_trans_cb(id, translate, NULL);
    qemu_plugin_register_atexit_cb(id, finish, NULL);
    return 0;
}
