#ifndef SJ_BULLET_ADJ_UNIT_TEST

/* =========================================================================
** Win64 Client Target Render FPS Unlock (SetNetbookMode MOVSS redirect)
** =========================================================================
** Configured by:
**   1. Environment variable STARVEJIT_TARGET_FPS (e.g. "144"; "0" disables)
**   2. File <exe_dir>\StarveJIT\target_fps.txt (first integer; e.g. "144")
**
** Default is 0 (disabled, vanilla 60 FPS).
** Valid active range: 30..480.
**
** Mechanism:
**   Scans .text for the unique SetNetbookMode anchor (F3 0F 11 89 D8 01 00 00,
**   `movss [rcx+0x1D8], xmm1`), then locates the 4 RIP-relative MOVSS loads
**   (xmm0/xmm1) matching exact IEEE-754 bit patterns:
**     [0] 0x3d088889 (1/30.0f - netbook frame time)
**     [1] 0x3c888889 (1/60.0f - normal  frame time)  -> redirected to 1/target
**     [2] 0x41f00000 (30.0f   - netbook FPS)
**     [3] 0x42700000 (60.0f   - normal  FPS)         -> redirected to target
**
**   Only the disp32 operands of [1] and [3] are redirected to two floats placed
**   in StarveJIT's near trampoline island (g_opt_island). Shared .rdata
**   constants and netbook mode (30 FPS) are never modified.
** ========================================================================= */

static int sj_read_target_fps_config(void)
{
  const char *env = getenv("STARVEJIT_TARGET_FPS");
  char *endp = NULL;
  long val;

  if (env && env[0] != '\0') {
    val = strtol(env, &endp, 10);
    if (endp != env) {
      if (val <= 0)
        return 0;
      if (val >= 30 && val <= 480)
        return (int)val;
    }
    return 0;
  }

  {
    char path[MAX_PATH];
    DWORD n = GetModuleFileNameA(NULL, path, MAX_PATH);
    if (n > 0 && n < MAX_PATH) {
      char *sep = strrchr(path, '\\');
      if (!sep)
        sep = strrchr(path, '/');
      if (sep) {
        size_t dir_len = (size_t)(sep - path + 1);
        const char *rel = "StarveJIT\\target_fps.txt";
        if (dir_len + strlen(rel) + 1 <= MAX_PATH) {
          FILE *fp;
          memcpy(path + dir_len, rel, strlen(rel) + 1);
          fp = fopen(path, "rb");
          if (fp) {
            char buf[64];
            size_t r = fread(buf, 1, sizeof(buf) - 1, fp);
            fclose(fp);
            buf[r] = '\0';
            val = strtol(buf, &endp, 10);
            if (endp != buf && val >= 30 && val <= 480)
              return (int)val;
          }
        }
      }
    }
  }
  return 0;
}

static int sj_pe_find_text_section(uintptr_t exe_base,
                                   const uint8_t **out_text,
                                   size_t *out_text_size,
                                   size_t *out_image_size)
{
  const IMAGE_DOS_HEADER *dos;
  const IMAGE_NT_HEADERS64 *nt;
  const IMAGE_SECTION_HEADER *sec;
  WORD i;

  if (!exe_base)
    return 0;
  dos = (const IMAGE_DOS_HEADER *)exe_base;
  if (dos->e_magic != IMAGE_DOS_SIGNATURE)
    return 0;
  nt = (const IMAGE_NT_HEADERS64 *)(exe_base + (uintptr_t)dos->e_lfanew);
  if (nt->Signature != IMAGE_NT_SIGNATURE ||
      nt->FileHeader.Machine != IMAGE_FILE_MACHINE_AMD64)
    return 0;

  *out_image_size = (size_t)nt->OptionalHeader.SizeOfImage;
  sec = IMAGE_FIRST_SECTION(nt);
  for (i = 0; i < nt->FileHeader.NumberOfSections; i++) {
    if (memcmp(sec[i].Name, ".text", 5) == 0 && sec[i].Misc.VirtualSize >= 16) {
      size_t vsz = (size_t)sec[i].Misc.VirtualSize;
      if ((size_t)sec[i].VirtualAddress + vsz <= *out_image_size) {
        *out_text = (const uint8_t *)(exe_base + (uintptr_t)sec[i].VirtualAddress);
        *out_text_size = vsz;
        return 1;
      }
    }
  }
  return 0;
}

static int sj_patch_rip_disp32(uint8_t *instr, const float *target,
                               const char *name)
{
  intptr_t diff = (intptr_t)((const uint8_t *)target - (instr + 8));
  int32_t disp;
  DWORD old_prot = 0;

  if (diff < INT32_MIN || diff > INT32_MAX) {
    if (g_opt_log)
      g_opt_log("EngineOpt skip %s: disp32 out of range", name);
    return 0;
  }
  disp = (int32_t)diff;

  if (!VirtualProtect(instr + 4, 4, PAGE_EXECUTE_READWRITE, &old_prot)) {
    if (g_opt_log)
      g_opt_log("EngineOpt skip %s: VirtualProtect failed (err=%lu)",
                name, (unsigned long)GetLastError());
    return 0;
  }
  memcpy(instr + 4, &disp, sizeof(disp));
  FlushInstructionCache(GetCurrentProcess(), instr, 8);
  VirtualProtect(instr + 4, 4, old_prot, &old_prot);
  return 1;
}

static int sj_install_target_fps(int *out_target_fps)
{
  static const uint8_t anchor[8] = {
    0xF3, 0x0F, 0x11, 0x89, 0xD8, 0x01, 0x00, 0x00
  };
  static const uint32_t expected_bits[4] = {
    0x3d088889u, /* 1.0f / 30.0f (netbook dt) */
    0x3c888889u, /* 1.0f / 60.0f (normal  dt) */
    0x41f00000u, /* 30.0f        (netbook fps) */
    0x42700000u  /* 60.0f        (normal  fps) */
  };

  int target_fps = sj_read_target_fps_config();
  const uint8_t *text = NULL;
  size_t text_sz = 0, img_sz = 0;
  size_t i, hits = 0;
  const uint8_t *anchor_hit = NULL;
  const uint8_t *win_start, *win_end, *p;
  uint8_t *movss_sites[4] = { NULL, NULL, NULL, NULL };
  int found = 0;
  float *slot;

  if (out_target_fps)
    *out_target_fps = target_fps;
  if (target_fps <= 0)
    return 0;

  if (!sj_pe_find_text_section(g_opt_exe_base, &text, &text_sz, &img_sz)) {
    if (g_opt_log)
      g_opt_log("EngineOpt skip TargetFPS: PE .text not found");
    return 0;
  }

  for (i = 0; i + sizeof(anchor) <= text_sz; i++) {
    if (memcmp(text + i, anchor, sizeof(anchor)) == 0) {
      hits++;
      anchor_hit = text + i;
      if (hits > 1)
        break;
    }
  }
  if (hits != 1 || !anchor_hit) {
    if (g_opt_log)
      g_opt_log("EngineOpt skip TargetFPS: anchor hits=%zu (expected 1)", hits);
    return 0;
  }

  /* Scan window around SetNetbookMode anchor for the 4 RIP-relative MOVSS loads. */
  win_start = (anchor_hit >= text + 0x40) ? (anchor_hit - 0x40) : text;
  win_end   = (anchor_hit + 0xA0 <= text + text_sz) ? (anchor_hit + 0xA0) : (text + text_sz);

  for (p = win_start; p + 8 <= win_end && found < 4; p++) {
    if (p[0] == 0xF3 && p[1] == 0x0F && p[2] == 0x10 &&
        (p[3] == 0x05 || p[3] == 0x0D)) {
      int32_t disp = 0;
      uintptr_t target_addr;
      memcpy(&disp, p + 4, sizeof(disp));
      target_addr = (uintptr_t)(p + 8) + (intptr_t)disp;
      if (target_addr >= g_opt_exe_base &&
          target_addr + 4 <= g_opt_exe_base + img_sz) {
        uint32_t bits = 0;
        memcpy(&bits, (const void *)target_addr, sizeof(bits));
        if (bits == expected_bits[found]) {
          movss_sites[found] = (uint8_t *)p;
          found++;
          p += 7; /* loop increment advances past this 8-byte instruction */
        }
      }
    }
  }

  if (found != 4) {
    if (g_opt_log)
      g_opt_log("EngineOpt skip TargetFPS: matched %d/4 MOVSS constants", found);
    return 0;
  }

  if (!g_opt_island) {
    g_opt_island = sj_opt_alloc_near_island(g_opt_exe_base + g_cli_rvas->island_anchor,
                                            SJ_OPT_ISLAND_SIZE);
    if (!g_opt_island) {
      if (g_opt_log)
        g_opt_log("EngineOpt skip TargetFPS: VirtualAlloc near island failed");
      return 0;
    }
  }
  if (g_opt_island_used + 16U > g_opt_island_cap) {
    if (g_opt_log)
      g_opt_log("EngineOpt skip TargetFPS: trampoline island exhausted");
    return 0;
  }

  slot = (float *)(g_opt_island + g_opt_island_used);
  slot[0] = 1.0f / (float)target_fps;
  slot[1] = (float)target_fps;

  if (!sj_patch_rip_disp32(movss_sites[1], &slot[0], "TargetFPS(dt)") ||
      !sj_patch_rip_disp32(movss_sites[3], &slot[1], "TargetFPS(fps)")) {
    return 0;
  }

  g_opt_island_used += 16U;
  return 1;
}

#endif /* !SJ_BULLET_ADJ_UNIT_TEST */
