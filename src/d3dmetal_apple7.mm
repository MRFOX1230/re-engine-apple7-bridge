// D3DMetal Apple7 (M1 / M1 Pro / M1 Max) Compatibility Bridge
//
// Hooks D3DMetal.framework's ID3D12Device::CheckFeatureSupport vtable & Wine
// unpack table in-memory on macOS side (zero Windows DLL modifications,
// Denuvo-safe) so D3D12 Agility SDK / RE Engine titles (e.g. PRAGMATA
// SKETCHBOOK) pass startup capability checks on Apple7 GPUs:
//   - D3D12_FEATURE_D3D12_OPTIONS9  (37): AtomicInt64OnTypedResourceSupported=1,
//                                         AtomicInt64OnGroupSharedSupported=1
//   - D3D12_FEATURE_D3D12_OPTIONS11 (40): AtomicInt64OnDescriptorHeapResourceSupported=1
//   - Unhandled newer Agility SDK feature queries (48..64, e.g. 54): zero-filled S_OK
// Also logs any Metal PSO compilation failures when D3DM_APPLE7_LOG=1.

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <mach/mach.h>
#import <objc/runtime.h>
#import <pthread.h>

#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace {

bool g_log_enabled = false;
FILE *g_log_file = nullptr;

void LogMsg(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
void LogMsg(const char *fmt, ...) {
  if (!g_log_enabled || !g_log_file)
    return;
  va_list ap;
  va_start(ap, fmt);
  std::vfprintf(g_log_file, fmt, ap);
  va_end(ap);
  std::fputc('\n', g_log_file);
  std::fflush(g_log_file);
}

#if defined(__x86_64__) || defined(__aarch64__)

pthread_mutex_t g_hook_mutex = PTHREAD_MUTEX_INITIALIZER;
bool g_d3dmetal_hooked = false;

int32_t PatchFeatureResult(uint32_t feature, void *data, uint32_t size, int32_t hr) {
  if (hr >= 0 && data) {
    // D3D12_FEATURE_D3D12_OPTIONS9 = 37
    if (feature == 37 && size >= 16) {
      uint32_t *u = static_cast<uint32_t *>(data);
      u[2] = 1; // AtomicInt64OnTypedResourceSupported
      u[3] = 1; // AtomicInt64OnGroupSharedSupported
    }
    // D3D12_FEATURE_D3D12_OPTIONS11 = 40
    if (feature == 40 && size >= 4) {
      uint32_t *u = static_cast<uint32_t *>(data);
      if (u[0] == 0) {
        u[0] = 1; // AtomicInt64OnDescriptorHeapResourceSupported
        LogMsg("[d3dmetal-apple7] Spoofed OPTIONS11.AtomicInt64OnDescriptorHeapResourceSupported = 1");
      }
    }
  } else if (hr < 0 && feature >= 48 && feature <= 64) {
    // Newer Agility SDK queries not yet in D3DMetal (e.g. query 54 = OPTIONS21)
    if (data && size > 0) {
      std::memset(data, 0, size);
    }
    LogMsg("[d3dmetal-apple7] Handled unsupported CheckFeatureSupport query %u (size=%u) -> S_OK",
           feature, size);
    hr = 0;
  }
  return hr;
}

#if defined(__x86_64__)
using PFN_CheckFeatureSupport_MS =
    int32_t(__attribute__((ms_abi)) *)(void *self, uint32_t feature, void *data, uint32_t size);
#else
using PFN_CheckFeatureSupport_MS =
    int32_t (*)(void *self, uint32_t feature, void *data, uint32_t size);
#endif

// Matches D3D12Device_CheckFeatureSupport_params in D3DMetal (x86_64 & arm64):
//   +0x00: void *this_ptr
//   +0x08: uint32_t feature (padded to 0x10)
//   +0x10: void *data
//   +0x18: uint32_t size
//   +0x1c: int32_t result (HRESULT)
struct CheckFeatureSupportUnpackParams {
  void *self;
  uint32_t feature;
  uint32_t _pad;
  void *data;
  uint32_t size;
  int32_t hr;
};

using PFN_CheckFeatureSupport_Unpack = int32_t (*)(CheckFeatureSupportUnpackParams *params);

PFN_CheckFeatureSupport_MS g_orig_vt_check = nullptr;
PFN_CheckFeatureSupport_Unpack g_orig_ut_check = nullptr;

#if defined(__x86_64__)
int32_t __attribute__((ms_abi)) HookedVTableCheckFeatureSupport(
    void *self, uint32_t feature, void *data, uint32_t size) {
  int32_t hr = g_orig_vt_check ? g_orig_vt_check(self, feature, data, size) : -2147024809;
  return PatchFeatureResult(feature, data, size, hr);
}
#elif defined(__aarch64__)
// Preserve x18 (Windows/Wine ARM64 TEB register) across the COM vtable hook,
// matching Apple's ID3D12Device15_CheckFeatureSupport wrapper in D3DMetal 4.x.
__attribute__((used, noinline)) static int32_t
HookedVTableCheckFeatureSupportArm64Impl(void *self, uint32_t feature, void *data,
                                         uint32_t size) asm("_d3dm_apple7_vt_impl");
static int32_t HookedVTableCheckFeatureSupportArm64Impl(void *self, uint32_t feature, void *data,
                                                        uint32_t size) {
  int32_t hr = g_orig_vt_check ? g_orig_vt_check(self, feature, data, size) : -2147024809;
  return PatchFeatureResult(feature, data, size, hr);
}

extern "C" int32_t HookedVTableCheckFeatureSupport(
    void *self, uint32_t feature, void *data, uint32_t size) asm("_d3dm_apple7_vt_hook");

__asm__(
    ".text\n"
    ".private_extern _d3dm_apple7_vt_hook\n"
    ".p2align 2\n"
    "_d3dm_apple7_vt_hook:\n"
    "  str x18, [sp, #-32]!\n"
    "  stp x29, x30, [sp, #16]\n"
    "  add x29, sp, #16\n"
    "  bl _d3dm_apple7_vt_impl\n"
    "  ldp x29, x30, [sp, #16]\n"
    "  ldr x18, [sp], #32\n"
    "  ret\n");
#endif

int32_t HookedUnpackCheckFeatureSupport(CheckFeatureSupportUnpackParams *params) {
  int32_t status = g_orig_ut_check ? g_orig_ut_check(params) : 0;
  if (params) {
    params->hr = PatchFeatureResult(params->feature, params->data, params->size, params->hr);
  }
  return status;
}

bool MakeSlotWritable(void **slot_addr) {
  vm_address_t addr = reinterpret_cast<vm_address_t>(slot_addr);
  vm_address_t page = trunc_page(addr);
  vm_size_t len = round_page(addr + sizeof(void *)) - page;
  kern_return_t kr = vm_protect(mach_task_self(), page, len, FALSE,
                                VM_PROT_READ | VM_PROT_WRITE);
  if (kr != KERN_SUCCESS) {
    kr = vm_protect(mach_task_self(), page, len, FALSE,
                    VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
  }
  return kr == KERN_SUCCESS;
}

void TryHookD3DMetalImage(const char *path) {
  if (!path)
    return;
  const char *slash = std::strrchr(path, '/');
  const char *base = slash ? (slash + 1) : path;
  if (std::strcmp(base, "D3DMetal") != 0)
    return;

  pthread_mutex_lock(&g_hook_mutex);
  if (g_d3dmetal_hooked) {
    pthread_mutex_unlock(&g_hook_mutex);
    return;
  }

  void *handle = dlopen(path, RTLD_LAZY | RTLD_NOLOAD);
  if (!handle) {
    pthread_mutex_unlock(&g_hook_mutex);
    return;
  }

  auto get_vt = reinterpret_cast<void **(*)(void)>(dlsym(handle, "D3D12Device_GetVTable"));
  auto get_ut = reinterpret_cast<void **(*)(void)>(dlsym(handle, "D3D12Device_GetUnpackTable"));
  auto get_sz = reinterpret_cast<uint32_t (*)(void)>(dlsym(handle, "D3D12Device_GetVTableSize"));

  if (get_vt && get_ut && get_sz) {
    // D3DMetal 4.0+ path (CrossOver 27+): dual COM vtable + Wine unpack table
    uint32_t sz = get_sz();
    void **vt = get_vt();
    void **ut = get_ut();
    constexpr uint32_t kCheckFeatureSupportSlot = 13;

    if (sz <= kCheckFeatureSupportSlot || !vt || !ut) {
      LogMsg("[d3dmetal-apple7] Invalid vtable size %u in %s", sz, path);
      pthread_mutex_unlock(&g_hook_mutex);
      return;
    }

    bool ok_vt = MakeSlotWritable(&vt[kCheckFeatureSupportSlot]);
    bool ok_ut = MakeSlotWritable(&ut[kCheckFeatureSupportSlot]);
    if (ok_vt && ok_ut) {
      g_orig_vt_check = reinterpret_cast<PFN_CheckFeatureSupport_MS>(vt[kCheckFeatureSupportSlot]);
      g_orig_ut_check =
          reinterpret_cast<PFN_CheckFeatureSupport_Unpack>(ut[kCheckFeatureSupportSlot]);
      vt[kCheckFeatureSupportSlot] = reinterpret_cast<void *>(&HookedVTableCheckFeatureSupport);
      ut[kCheckFeatureSupportSlot] = reinterpret_cast<void *>(&HookedUnpackCheckFeatureSupport);
      g_d3dmetal_hooked = true;
      LogMsg("[d3dmetal-apple7] Armed D3DMetal 4.x hook on %s (slot=%u vt=%p ut=%p)", path,
             kCheckFeatureSupportSlot, (void *)vt, (void *)ut);
    } else {
      LogMsg("[d3dmetal-apple7] vm_protect failed (vt=%d ut=%d) on %s", ok_vt, ok_ut, path);
    }
    pthread_mutex_unlock(&g_hook_mutex);
    return;
  }

  // D3DMetal 3.0 fallback path (CrossOver 26.3): direct MS-ABI C++ vtable (_ZTV11D3D12Device)
  auto ztv = reinterpret_cast<void **>(dlsym(handle, "_ZTV11D3D12Device"));
  void *target_fn = dlsym(handle, "_ZN11D3D12Device19CheckFeatureSupportE13D3D12_FEATUREPvj");
  if (ztv && target_fn) {
    int patched = 0;
    for (uint32_t i = 0; i < 128; i++) {
      if (ztv[i] == target_fn) {
        if (MakeSlotWritable(&ztv[i])) {
          g_orig_vt_check = reinterpret_cast<PFN_CheckFeatureSupport_MS>(target_fn);
          ztv[i] = reinterpret_cast<void *>(&HookedVTableCheckFeatureSupport);
          patched++;
          LogMsg("[d3dmetal-apple7] Armed D3DMetal 3.x hook on %s (_ZTV11D3D12Device[%u]=%p)",
                 path, i, (void *)&ztv[i]);
        }
      }
    }
    if (patched > 0) {
      g_d3dmetal_hooked = true;
      pthread_mutex_unlock(&g_hook_mutex);
      return;
    }
  }

  LogMsg("[d3dmetal-apple7] Unsupported D3DMetal layout in %s", path);
  pthread_mutex_unlock(&g_hook_mutex);
}

void OnImageAdded(const struct mach_header * /*mh*/, intptr_t /*slide*/) {
  uint32_t count = _dyld_image_count();
  for (uint32_t i = 0; i < count; i++) {
    const char *name = _dyld_get_image_name(i);
    if (name && std::strstr(name, "D3DMetal")) {
      TryHookD3DMetalImage(name);
      if (g_d3dmetal_hooked)
        break;
    }
  }
}

#endif // defined(__x86_64__) || defined(__aarch64__)

// Monitor Metal compute/render PSO compilation errors if logging is enabled.
static IMP g_orig_newComputeSync = nullptr;
id HookedNewComputeSync(id self, SEL _cmd, id desc, NSUInteger options, id *reflection, NSError **error) {
  NSError *localErr = nil;
  NSError **errPtr = error ? error : &localErr;
  id pso = ((id (*)(id, SEL, id, NSUInteger, id *, NSError **))g_orig_newComputeSync)(
      self, _cmd, desc, options, reflection, errPtr);
  if (!pso && g_log_enabled) {
    NSError *e = *errPtr;
    LogMsg("[d3dmetal-apple7] Compute PSO FAILED: %s",
           e ? [[e localizedDescription] UTF8String] : "unknown");
  }
  return pso;
}

static IMP g_orig_newComputeAsync = nullptr;
void HookedNewComputeAsync(id self, SEL _cmd, id desc, NSUInteger options,
                           void (^handler)(id, id, NSError *)) {
  void (^wrapped)(id, id, NSError *) = ^(id pso, id refl, NSError *err) {
    if (!pso && g_log_enabled) {
      LogMsg("[d3dmetal-apple7] Compute PSO async FAILED: %s",
             err ? [[err localizedDescription] UTF8String] : "unknown");
    }
    if (handler)
      handler(pso, refl, err);
  };
  ((void (*)(id, SEL, id, NSUInteger, id))g_orig_newComputeAsync)(self, _cmd, desc, options, wrapped);
}

void HookMetalErrorLogger() {
  if (!g_log_enabled)
    return;
  id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
  if (!dev)
    return;
  Class cls = object_getClass((id)dev);
  if (!cls)
    return;

  SEL s1 = @selector(newComputePipelineStateWithDescriptor:options:reflection:error:);
  if (Method m1 = class_getInstanceMethod(cls, s1)) {
    g_orig_newComputeSync = method_setImplementation(m1, (IMP)HookedNewComputeSync);
  }
  SEL s2 = @selector(newComputePipelineStateWithDescriptor:options:completionHandler:);
  if (Method m2 = class_getInstanceMethod(cls, s2)) {
    g_orig_newComputeAsync = method_setImplementation(m2, (IMP)HookedNewComputeAsync);
  }
}

__attribute__((constructor)) void D3DMetalApple7Init() {
  const char *logEnv = std::getenv("D3DM_APPLE7_LOG");
  if (logEnv && std::strcmp(logEnv, "1") == 0) {
    g_log_enabled = true;
    g_log_file = std::fopen("/tmp/d3dmetal-apple7.log", "a");
#if defined(__aarch64__)
    constexpr const char *kArch = "arm64";
#elif defined(__x86_64__)
    constexpr const char *kArch = "x86_64";
#else
    constexpr const char *kArch = "unknown";
#endif
    LogMsg("[d3dmetal-apple7] Loaded into pid=%d prog=%s arch=%s", getpid(), getprogname(), kArch);
  }

#if defined(__x86_64__) || defined(__aarch64__)
  _dyld_register_func_for_add_image(OnImageAdded);
#endif
  HookMetalErrorLogger();
}

} // namespace
