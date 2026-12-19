/* Boolean startup options shared by the Linux and Windows DST runtimes. */
#ifndef SJ_DST_ENV_H
#define SJ_DST_ENV_H

#include <stdlib.h>
#include <string.h>

/* Unset and empty values select the option's default. */
static inline int sj_env_is_true(const char *name)
{
  const char *v = getenv(name);
  return (v && v[0] != '\0' && strcmp(v, "0") != 0);
}

static inline int sj_env_is_false(const char *name)
{
  const char *v = getenv(name);
  return (v && strcmp(v, "0") == 0);
}

#endif
