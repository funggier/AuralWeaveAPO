// Passive endpoint monitor. Does not start WASAPI capture, play, record,
// reset/stop Windows audio, install a driver, or load an APO into audiodg.exe.
// Uses IAudioMeterInformation and read-only Windows process/service queries.
// Zero peak in a sample is NOT proof of an audio dropout.
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <mmdeviceapi.h>
#include <endpointvolume.h>
#include <tlhelp32.h>
#include <wrl/client.h>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cwchar>
#include <limits>

using Microsoft::WRL::ComPtr;

static DWORD AudioEnginePid() noexcept {
    HANDLE snapshot=CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS,0);
    if(snapshot==INVALID_HANDLE_VALUE)return 0;
    PROCESSENTRY32W item{};
    item.dwSize=sizeof(item);
    DWORD pid=0;
    if(Process32FirstW(snapshot,&item)) {
        do {
            if(_wcsicmp(item.szExeFile,L"audiodg.exe")==0) {
                pid=item.th32ProcessID;
                break;
            }
        }while(Process32NextW(snapshot,&item));
    }
    CloseHandle(snapshot);
    return pid;
}

static DWORD AudioServiceState(SC_HANDLE service) noexcept {
    if(!service)return 0;
    SERVICE_STATUS_PROCESS status{};
    DWORD returned=0;
    if(!QueryServiceStatusEx(service,SC_STATUS_PROCESS_INFO,
        reinterpret_cast<LPBYTE>(&status),sizeof(status),&returned))return 0;
    return status.dwCurrentState;
}

static void Timestamp(char (&value)[36]) noexcept {
    SYSTEMTIME st{};
    GetLocalTime(&st);
    sprintf_s(value,"%04u-%02u-%02uT%02u:%02u:%02u.%03u",
       st.wYear,st.wMonth,st.wDay,st.wHour,st.wMinute,
       st.wSecond,st.wMilliseconds);
}

static bool ParseNumber(const wchar_t* input,unsigned& result,
                        unsigned lower,unsigned upper) noexcept {
    if(!input || !*input)return false;
    wchar_t* end=nullptr;
    const auto v=wcstoul(input,&end,10);
    if(!end || *end || v<lower || v>upper)return false;
    result=static_cast<unsigned>(v);
    return true;
}

int wmain(int argc,wchar_t** argv) {
    const wchar_t* endpointId=nullptr;
    const wchar_t* csvPath=nullptr;
    unsigned durationSeconds=30;
    unsigned intervalMs=1000;
    for(int i=1;i<argc;++i) {
        if(i+1>=argc){std::puts("FAIL: missing option value");return 2;}
        if(wcscmp(argv[i],L"--device-id")==0) endpointId=argv[++i];
        else if(wcscmp(argv[i],L"--seconds")==0) {
            if(!ParseNumber(argv[++i],durationSeconds,1,3600))return 2;
        }else if(wcscmp(argv[i],L"--interval-ms")==0){
            if(!ParseNumber(argv[++i],intervalMs,200,10000))return 2;
        }else if(wcscmp(argv[i],L"--csv")==0) csvPath=argv[++i];
        else {std::puts("FAIL: unknown argument");return 2;}
    }
    if(!endpointId || !csvPath ||
       !(endpointId[0]==L'S' || endpointId[0]==L'{')) {
        std::puts("Usage: AuralWeaveAPOEndpointMonitor.exe "
            "--device-id <exact-capture-MMDevice-ID> --seconds 60 "
            "--interval-ms 1000 --csv <local-path>");
        return 2;
    }
    const wchar_t* id=endpointId;
    if(_wcsnicmp(id,L"SWD\\MMDEVAPI\\",13)==0)id+=13;
    if(wcsncmp(id,L"{0.0.1.00000000}.",17)!=0){
        std::puts("FAIL: use an exact Windows CAPTURE MMDevice endpoint ID.");
        return 3;
    }
    FILE* file=nullptr;
    if(_wfopen_s(&file,csvPath,L"wx") || !file) {
        std::puts("FAIL: CSV must have a new writable path. No files overwritten.");
        return 4;
    }
    fprintf(file,"local_timestamp,peak_amplitude,peak_dbfs,audiodg_pid,"
                 "audio_service_running,meter_status,possible_silence,engine_pid_changed\n");
    fflush(file);
    const HRESULT init=CoInitializeEx(nullptr,COINIT_MULTITHREADED);
    ComPtr<IMMDeviceEnumerator> enumerator;
    ComPtr<IMMDevice> endpoint;
    ComPtr<IAudioMeterInformation> meter;
    HRESULT meterHr=init;
    if(SUCCEEDED(init)) {
        meterHr=CoCreateInstance(__uuidof(MMDeviceEnumerator),nullptr,
                                 CLSCTX_ALL,IID_PPV_ARGS(&enumerator));
        if(SUCCEEDED(meterHr))meterHr=enumerator->GetDevice(id,&endpoint);
        if(SUCCEEDED(meterHr))meterHr=endpoint->Activate(
            __uuidof(IAudioMeterInformation),CLSCTX_ALL,nullptr,
            reinterpret_cast<void**>(meter.GetAddressOf()));
    }
    SC_HANDLE manager=OpenSCManagerW(nullptr,nullptr,SC_MANAGER_CONNECT);
    SC_HANDLE service=manager ? OpenServiceW(manager,L"Audiosrv",SERVICE_QUERY_STATUS)
                              : nullptr;

    if(FAILED(meterHr)) {
        std::printf("NOTE: endpoint meter unavailable HRESULT=0x%08lx; "
                    "process/service observation will continue.\n",
                    static_cast<unsigned long>(meterHr));
    }else {
        std::puts("PASS: read-only Windows endpoint meter available; "
                  "no capture session opened.");
    }
    std::puts("Observation cannot distinguish intentional silence "
              "from a dropout without an independent reference signal.");
    const ULONGLONG started=GetTickCount64();
    const ULONGLONG stopAt=started+durationSeconds*1000ULL;
    DWORD previousPid=0;
    unsigned silentMs=0;
    unsigned samples=0, suspectedSilent=0, engineChanges=0;
    while(GetTickCount64()<stopAt) {
        const DWORD pid=AudioEnginePid();
        const DWORD state=AudioServiceState(service);
        const bool changed=(previousPid!=0 && pid!=previousPid);
        if(changed)++engineChanges;
        previousPid=pid;
        float peak=-1.0f;
        HRESULT hr=meter ? meter->GetPeakValue(&peak) : meterHr;
        const bool valid=SUCCEEDED(hr) && std::isfinite(peak) &&
                         peak>=0.0f && peak<=1.0f;
        if(!valid)peak=-1.0f;
        const float dbfs=valid && peak>0.0f ? 20.0f*std::log10(peak) :
                         valid ? -140.0f : -999.0f;
        // "possible_silence" is simply a two-second run of low endpoint
        // meter values; NOT a confirmed glitch, dropout, or APO failure.
        if(valid && dbfs< -65.0f) {
            silentMs=std::min(10000U,silentMs+intervalMs);
        }else silentMs=0;
        const bool potentialSilence=(silentMs>=2000);
        if(potentialSilence)++suspectedSilent;
        char time[36]{};
        Timestamp(time);
        fprintf(file,"%s,%.8f,%.2f,%lu,%d,%s,%d,%d\n",time,peak,dbfs,
                static_cast<unsigned long>(pid),
                state==SERVICE_RUNNING?1:0,valid?"OK":"UNAVAILABLE",
                potentialSilence?1:0,changed?1:0);
        fflush(file);
        if(samples==0 || potentialSilence || changed || samples%10==0){
            std::printf("%s peak %.2f dBFS audiodg=%lu "
                        "service=%s meter=%s%s\n",
                        time,dbfs,static_cast<unsigned long>(pid),
                        state==SERVICE_RUNNING?"RUNNING":"NOT_RUNNING_OR_UNKNOWN",
                        valid?"OK":"UNAVAILABLE",
                        potentialSilence?" POSSIBLE_SILENCE":"");
        }
        ++samples;
        const ULONGLONG now=GetTickCount64();
        if(now>=stopAt)break;
        Sleep(static_cast<DWORD>(
            std::min<ULONGLONG>(intervalMs,stopAt-now)));
    }
    if(service)CloseServiceHandle(service);
    if(manager)CloseServiceHandle(manager);
    if(SUCCEEDED(init))CoUninitialize();
    fclose(file);
    std::printf("PASS: passive observation samples=%u, audiodg_pid_changes=%u, "
                "low_peak_samples=%u; no audio content recorded.\n",
                samples,engineChanges,suspectedSilent);
    return 0;
}
