#pragma once
// Opt-in, process-local telemetry for the isolated capture APO.
//
// Only Initialize() may create the shared mapping. APOProcess() performs
// aligned Interlocked increments on committed memory; it never allocates,
// locks, logs, opens handles, or performs operating-system I/O.
//
// The diagnostic is best-effort: access denied in a protected AudioDG must
// NOT prevent audio initialization or processing. Disabled by default.
// Counters are observational only and contain no audio samples.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <sddl.h>
#include <atomic>
#include <mutex>
#include <cwchar>

namespace auralweave::apo::runtime_probe {
constexpr DWORD kMagic=0x50574141;  // "AAWP" private diagnostic header
constexpr DWORD kVersion=1;
struct alignas(8) Shared final {
    DWORD magic;
    DWORD version;
    DWORD pid;
    DWORD reserved;
    volatile LONG64 initializeCalls;
    volatile LONG64 lockCalls;
    volatile LONG64 processCalls;
    volatile LONG64 validFrames;
};
static_assert(sizeof(Shared)==48);
inline std::atomic<Shared*> gView{nullptr};
inline std::once_flag gOnce;

inline bool enabled() noexcept {
    // Lab-only override for the standalone synthetic smoke executable.
    // It is intentionally NOT honored in audiodg.exe or arbitrary host apps.
    wchar_t exe[MAX_PATH]{};
    const DWORD count=GetModuleFileNameW(nullptr,exe,MAX_PATH);
    if(count>0 && count<MAX_PATH) {
        const wchar_t* leaf=wcsrchr(exe,L'\\');
        leaf=leaf ? leaf+1 : exe;
        if(_wcsicmp(leaf,L"AuralWeaveAPOSmoke.exe")==0) {
            wchar_t flag[4]{};
            if(GetEnvironmentVariableW(
                  L"AURALWEAVE_APO_TEST_RUNTIME_PROBE",flag,4)==1 &&
               flag[0]==L'1') return true;
        }
    }
    HKEY key=nullptr;
    if(RegOpenKeyExW(HKEY_LOCAL_MACHINE,L"SOFTWARE\\AuralWeaveAPO",0,
                     KEY_QUERY_VALUE,&key)!=ERROR_SUCCESS) return false;
    DWORD value=0,kind=0,bytes=sizeof(value);
    const LONG result=RegQueryValueExW(
        key,L"DiagnosticRuntimeProbeEnabled",nullptr,&kind,
        reinterpret_cast<BYTE*>(&value),&bytes);
    RegCloseKey(key);
    return result==ERROR_SUCCESS && kind==REG_DWORD &&
           bytes==sizeof(DWORD) && value==1;
}

// This is called only outside realtime, from isolated Capture Initialize.
inline void initialize() noexcept {
    try {
        std::call_once(gOnce, [] {
            if(!enabled()) return;
            PSECURITY_DESCRIPTOR descriptor=nullptr;
            constexpr wchar_t kDacl[] =
              L"D:P(A;;GA;;;SY)(A;;GA;;;BA)(A;;GA;;;LS)(A;;GR;;;AU)";
            if(!ConvertStringSecurityDescriptorToSecurityDescriptorW(
                  kDacl,SDDL_REVISION_1,&descriptor,nullptr)) return;
            SECURITY_ATTRIBUTES attrs{sizeof(attrs),descriptor,FALSE};
            wchar_t name[100]{};
            HANDLE section=nullptr;
            // Global namespace allows an elevated observer in another session
            // to inspect protected AudioDG; Local fallback if unavailable.
            for(const wchar_t* space : {L"Global",L"Local"}) {
                if(swprintf_s(name,L"%s\\AuralWeaveAPO.Trace.%lu",
                              space,GetCurrentProcessId())<0) continue;
                section=CreateFileMappingW(INVALID_HANDLE_VALUE,&attrs,
                          PAGE_READWRITE,0,sizeof(Shared),name);
                if(section) {
                    if(GetLastError()==ERROR_ALREADY_EXISTS) {
                        CloseHandle(section);
                        section=nullptr;  // do not accept a pre-created section
                        continue;
                    }
                    break;
                }
            }
            LocalFree(descriptor);
            if(!section) return;
            auto* view=static_cast<Shared*>(MapViewOfFile(
                   section,FILE_MAP_ALL_ACCESS,0,0,sizeof(Shared)));
            if(!view){CloseHandle(section);return;}
            ZeroMemory(view,sizeof(Shared));
            view->magic=kMagic;
            view->version=kVersion;
            view->pid=GetCurrentProcessId();
            // Lifetime intentionally follows the host process: this small
            // memory-only section is not released during a realtime callback.
            gView.store(view,std::memory_order_release);
        });
    }catch(...) {
        // Diagnostic failures must never make an APO uninitializable.
    }
    if(auto* p=gView.load(std::memory_order_acquire))
        InterlockedIncrement64(&p->initializeCalls);
}
inline void locked() noexcept {
    if(auto* p=gView.load(std::memory_order_relaxed))
        InterlockedIncrement64(&p->lockCalls);
}
inline void processed(UINT32 frames,bool valid) noexcept {
    if(auto* p=gView.load(std::memory_order_relaxed)) {
        InterlockedIncrement64(&p->processCalls);
        if(valid && frames)
            InterlockedExchangeAdd64(&p->validFrames,static_cast<LONG64>(frames));
    }
}
} // namespace auralweave::apo::runtime_probe
