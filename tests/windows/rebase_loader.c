#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <tlhelp32.h>
#include <stdint.h>
#include <stdio.h>

static int image_layout(const char *path, uint64_t *preferred, uint32_t *size) {
    HANDLE file = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ, NULL,
                              OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (file == INVALID_HANDLE_VALUE) return 0;
    IMAGE_DOS_HEADER dos;
    DWORD got = 0;
    if (!ReadFile(file, &dos, sizeof dos, &got, NULL) || got != sizeof dos ||
        dos.e_magic != IMAGE_DOS_SIGNATURE ||
        SetFilePointer(file, dos.e_lfanew, NULL, FILE_BEGIN) == INVALID_SET_FILE_POINTER) {
        CloseHandle(file); return 0;
    }
    DWORD signature = 0;
    IMAGE_FILE_HEADER coff;
    WORD magic = 0;
    if (!ReadFile(file, &signature, sizeof signature, &got, NULL) || got != sizeof signature ||
        signature != IMAGE_NT_SIGNATURE ||
        !ReadFile(file, &coff, sizeof coff, &got, NULL) || got != sizeof coff ||
        !ReadFile(file, &magic, sizeof magic, &got, NULL) || got != sizeof magic ||
        magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC ||
        SetFilePointer(file, dos.e_lfanew + 24 + 24, NULL, FILE_BEGIN) == INVALID_SET_FILE_POINTER) {
        CloseHandle(file); return 0;
    }
    // PE32+ OptionalHeader.ImageBase is byte 24, SizeOfImage is byte 56.
    if (SetFilePointer(file, dos.e_lfanew + 24 + 24, NULL, FILE_BEGIN) == INVALID_SET_FILE_POINTER ||
        !ReadFile(file, preferred, sizeof *preferred, &got, NULL) || got != sizeof *preferred ||
        SetFilePointer(file, dos.e_lfanew + 24 + 56, NULL, FILE_BEGIN) == INVALID_SET_FILE_POINTER ||
        !ReadFile(file, size, sizeof *size, &got, NULL) || got != sizeof *size) {
        CloseHandle(file); return 0;
    }
    CloseHandle(file);
    return 1;
}

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    uint64_t preferred = 0;
    uint32_t image_size = 0;
    if (!image_layout(argv[1], &preferred, &image_size)) {
        fputs("cannot read PE32+ image layout\n", stderr); return 3;
    }

    char command[32768];
    if (snprintf(command, sizeof command, "\"%s\"", argv[1]) < 0) return 4;
    STARTUPINFOA si = {0}; si.cb = sizeof si;
    PROCESS_INFORMATION pi = {0};
    if (!CreateProcessA(argv[1], command, NULL, NULL, FALSE, CREATE_SUSPENDED,
                        NULL, NULL, &si, &pi)) {
        fprintf(stderr, "CreateProcess failed: %lu\n", GetLastError()); return 5;
    }
    ResumeThread(pi.hThread);
    Sleep(150);
    if (WaitForSingleObject(pi.hProcess, 0) != WAIT_TIMEOUT) {
        fputs("probe process exited before inspection\n", stderr);
        CloseHandle(pi.hThread); CloseHandle(pi.hProcess); return 6;
    }

    HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPMODULE | TH32CS_SNAPMODULE32,
                                                pi.dwProcessId);
    MODULEENTRY32 module = {0}; module.dwSize = sizeof module;
    if (snapshot == INVALID_HANDLE_VALUE || !Module32First(snapshot, &module)) {
        fprintf(stderr, "module snapshot failed: %lu\n", GetLastError());
        if (snapshot != INVALID_HANDLE_VALUE) CloseHandle(snapshot);
        TerminateProcess(pi.hProcess, 0);
        CloseHandle(pi.hThread); CloseHandle(pi.hProcess); return 7;
    }
    uintptr_t base = (uintptr_t)module.modBaseAddr;
    SuspendThread(pi.hThread);
    CONTEXT context = {0}; context.ContextFlags = CONTEXT_CONTROL;
    int got_context = GetThreadContext(pi.hThread, &context);
    ResumeThread(pi.hThread);
    uintptr_t ip = (uintptr_t)context.Rip;
    int running_inside_image = got_context && ip >= base && ip - base < image_size;
    int rebased = (uint64_t)base != preferred;

    TerminateProcess(pi.hProcess, 0);
    CloseHandle(snapshot); CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
    if (!rebased || !running_inside_image) {
        fprintf(stderr, "preferred=%llx loaded=%llx rip=%llx size=%x\n",
                (unsigned long long)preferred, (unsigned long long)base,
                (unsigned long long)ip, image_size);
        return 8;
    }
    printf("PE rebased and executing: preferred=%llx loaded=%llx\n",
           (unsigned long long)preferred, (unsigned long long)base);
    return 0;
}
