/* Shared by the runtime and the standalone oracle. Each compiled profile
** owns its tables and callbacks. Select once, before allocating per-profile
** state, and only run the selected profile's cleanup. */
typedef void (*SjProfileStop)(void);

#ifdef SJ_DST_VARIANT
SjProfileStop SJ_VARIANT(sj_try_profile)(uintptr_t base, const IMAGE_NT_HEADERS64 *nt)
#else
static SjProfileStop sj_try_profile(uintptr_t base, const IMAGE_NT_HEADERS64 *nt)
#endif
{
  size_t i;
  for (i = 0; i < sizeof(g_profiles) / sizeof(g_profiles[0]); i++) {
    if (nt->FileHeader.TimeDateStamp == g_profiles[i].timestamp &&
        nt->OptionalHeader.SizeOfImage == g_profiles[i].size_of_image &&
        nt->OptionalHeader.AddressOfEntryPoint == g_profiles[i].entry_point) {
      sj_start_profile(base, &g_profiles[i]);
      return sj_stop_profile;
    }
  }
  return NULL;
}

#ifndef SJ_DST_VARIANT
#include "dbghelp_proxy.h"

/* --- Lazy-forwarding proxy for real system32\dbghelp.dll ----------------- */

void *g_dbghelp_procs[SJ_DBGHELP_NUM_EXPORTS] = { 0 };
static HMODULE volatile g_real_dbghelp = NULL;
HMODULE sj_dst_win64_module = NULL;

void *sj_resolve_dbghelp(uint32_t idx)
{
  HMODULE mod;
  FARPROC fn;

  if (idx >= SJ_DBGHELP_NUM_EXPORTS)
    return NULL;

  mod = (HMODULE)g_real_dbghelp;
  if (!mod) {
    char sysdir[MAX_PATH];
    char path[MAX_PATH + 32];
    UINT n = GetSystemDirectoryA(sysdir, (UINT)sizeof(sysdir));
    if (n == 0 || n >= sizeof(sysdir) - 16)
      return NULL;
    snprintf(path, sizeof(path), "%s\\dbghelp.dll", sysdir);
    HMODULE loaded = LoadLibraryA(path);
    if (!loaded)
      return NULL;
    if (loaded == sj_dst_win64_module) {
      /* Guard against self-recursion if system32 resolves back to this proxy. */
      FreeLibrary(loaded);
      return NULL;
    }
    HMODULE prev = (HMODULE)InterlockedCompareExchangePointer(
        (PVOID volatile *)&g_real_dbghelp, loaded, NULL);
    if (prev != NULL) {
      FreeLibrary(loaded);
      mod = prev;
    } else {
      mod = loaded;
    }
  }

  fn = GetProcAddress(mod, g_dbghelp_names[idx]);
  if (fn) {
    HMODULE fn_mod = NULL;
    if (GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                           GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                           (LPCSTR)(uintptr_t)fn, &fn_mod) &&
        fn_mod == sj_dst_win64_module) {
      return NULL;
    }
    InterlockedExchangePointer(&g_dbghelp_procs[idx], (PVOID)fn);
  }
  return (void *)fn;
}

#define SJ_DST_BUILD(id) extern SjProfileStop sj_try_profile_##id(uintptr_t, const IMAGE_NT_HEADERS64 *);
#include "../builds/compat.inc"
#undef SJ_DST_BUILD

static SjProfileStop sj_start_host(uintptr_t base)
{
  const IMAGE_DOS_HEADER *dos = (const IMAGE_DOS_HEADER *)base;
  const IMAGE_NT_HEADERS64 *nt;
  SjProfileStop stop;
  if (!dos || dos->e_magic != IMAGE_DOS_SIGNATURE)
    return NULL;
  nt = (const IMAGE_NT_HEADERS64 *)(base + (uintptr_t)dos->e_lfanew);
  if (nt->Signature != IMAGE_NT_SIGNATURE ||
      nt->FileHeader.Machine != IMAGE_FILE_MACHINE_AMD64)
    return NULL;
  stop = sj_try_profile(base, nt);
#define SJ_DST_BUILD(id) if (!stop) stop = sj_try_profile_##id(base, nt);
#include "../builds/compat.inc"
#undef SJ_DST_BUILD
  return stop;
}

BOOL WINAPI DllMain(HINSTANCE module, DWORD reason, LPVOID reserved)
{
  static SjProfileStop stop;
  if (reason == DLL_PROCESS_ATTACH) {
    sj_dst_win64_module = (HMODULE)module;
    DisableThreadLibraryCalls(module);
    stop = sj_start_host((uintptr_t)GetModuleHandleA(NULL));
  } else if (reason == DLL_PROCESS_DETACH && !reserved && stop) {
    stop();
  }
  return TRUE;
}
#endif
