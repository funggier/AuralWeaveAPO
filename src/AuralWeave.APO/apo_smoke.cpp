// Real Windows Audio Engine interface smoke test; does not attach audio endpoints.
#define NOMINMAX
#include <windows.h>
#include <audioenginebaseapo.h>
#include <audiomediatype.h>
#include <ks.h>
#include <ksmedia.h>
#include <cstdio>
#include <initializer_list>
#include <cmath>
#include <cwchar>

constexpr CLSID capture = {0xe47aa197,0x5291,0x473d,{0x98,0x5c,0x92,0x21,0xe4,0xaa,0x63,0x81}};
constexpr CLSID render = {0x4d805e1c,0x63a6,0x4e5c,{0xa7,0x36,0xfa,0xb6,0x6f,0x33,0x94,0x91}};
constexpr CLSID captureIsolated = {0xace16894,0x1ff3,0x42b3,{0x88,0xc2,0xc0,0x6b,0xcb,0x64,0xa4,0x4b}};
constexpr CLSID renderIsolated = {0x6a4f36ac,0x3383,0x408d,{0x9c,0xe4,0x53,0xb6,0xc3,0x50,0xc8,0xaf}};
using GetClassFn = HRESULT (__stdcall*)(REFCLSID,REFIID,void**);
using CanUnloadFn = HRESULT (__stdcall*)();

int main() {
    // Opt into the process-only runtime counters without changing HKLM.
    SetEnvironmentVariableW(L"AURALWEAVE_APO_TEST_RUNTIME_PROBE",L"1");
    HMODULE dll=LoadLibraryW(L"AuralWeaveAPO.dll");
    if(!dll){std::puts("FAIL: LoadLibrary");return 1;}
    auto create=reinterpret_cast<GetClassFn>(GetProcAddress(dll,"DllGetClassObject"));
    auto unload=reinterpret_cast<CanUnloadFn>(GetProcAddress(dll,"DllCanUnloadNow"));
    if(!create||!unload){std::puts("FAIL: COM exports");return 2;}
    for(const CLSID& clsid : {capture,render,captureIsolated,renderIsolated}) {
        IClassFactory* factory=nullptr;
        HRESULT hr=create(clsid,IID_IClassFactory,reinterpret_cast<void**>(&factory));
        if(FAILED(hr)||!factory){std::puts("FAIL: COM factory");return 3;}
        IAudioProcessingObject* apo=nullptr;
        hr=factory->CreateInstance(nullptr,__uuidof(IAudioProcessingObject),
                                   reinterpret_cast<void**>(&apo));
        if(FAILED(hr)||!apo){std::puts("FAIL: COM APO");return 4;}
        IAudioSystemEffects* fx=nullptr;
        hr=apo->QueryInterface(__uuidof(IAudioSystemEffects),reinterpret_cast<void**>(&fx));
        if(FAILED(hr)||!fx){std::puts("FAIL: sys fx");return 5;}
        fx->Release();
        APO_REG_PROPERTIES* props=nullptr;
        hr=apo->GetRegistrationProperties(&props);
        if(FAILED(hr)||!props||props->clsid!=clsid||props->u32NumAPOInterfaces!=1||props->iidAPOInterfaceList[0]!=__uuidof(IAudioProcessingObject)){std::puts("FAIL: APO interface registration properties");return 6;}
        CoTaskMemFree(props);
        APOInitBaseStruct init{sizeof(APOInitBaseStruct),clsid};
        hr=apo->Initialize(sizeof(init),reinterpret_cast<BYTE*>(&init));
        if(FAILED(hr)){std::printf("FAIL: Initialize 0x%08lx\n",hr);return 7;}

        // Exercise format negotiation and actual RT processing against host buffers.
        UNCOMPRESSEDAUDIOFORMAT format{
            KSDATAFORMAT_SUBTYPE_IEEE_FLOAT,2,4,32,48000.0f,KSAUDIO_SPEAKER_STEREO
        };
        IAudioMediaType* media=nullptr;
        hr=CreateAudioMediaTypeFromUncompressedAudioFormat(&format,&media);
        if(FAILED(hr)||!media){std::printf("FAIL: media type 0x%08lx\n",hr);return 8;}
        alignas(16) float input[4]={0.25f,-0.5f,0.75f,-0.9f};
        alignas(16) float output[4]={0,0,0,0};
        APO_CONNECTION_DESCRIPTOR din{
            APO_CONNECTION_BUFFER_TYPE_EXTERNAL,reinterpret_cast<UINT_PTR>(input),
            2,media,APO_CONNECTION_DESCRIPTOR_SIGNATURE
        };
        APO_CONNECTION_DESCRIPTOR dout{
            APO_CONNECTION_BUFFER_TYPE_EXTERNAL,reinterpret_cast<UINT_PTR>(output),
            2,media,APO_CONNECTION_DESCRIPTOR_SIGNATURE
        };
        APO_CONNECTION_DESCRIPTOR* ins[]={&din};
        APO_CONNECTION_DESCRIPTOR* outs[]={&dout};
        IAudioProcessingObjectConfiguration* config=nullptr;
        hr=apo->QueryInterface(__uuidof(IAudioProcessingObjectConfiguration),
                               reinterpret_cast<void**>(&config));
        if(FAILED(hr)||!config){std::puts("FAIL: configuration interface");return 9;}
        hr=config->LockForProcess(1,ins,1,outs);
        if(FAILED(hr)){std::printf("FAIL: LockForProcess 0x%08lx\n",hr);return 10;}
        IAudioProcessingObjectRT* rt=nullptr;
        hr=apo->QueryInterface(__uuidof(IAudioProcessingObjectRT),
                               reinterpret_cast<void**>(&rt));
        if(FAILED(hr)||!rt){std::puts("FAIL: RT interface");return 11;}
        APO_CONNECTION_PROPERTY inputProp{
            reinterpret_cast<UINT_PTR>(input),2,BUFFER_VALID,APO_CONNECTION_PROPERTY_SIGNATURE
        };
        APO_CONNECTION_PROPERTY outputProp{
            reinterpret_cast<UINT_PTR>(output),0,BUFFER_INVALID,APO_CONNECTION_PROPERTY_SIGNATURE
        };
        APO_CONNECTION_PROPERTY* inputProps[]={&inputProp};
        APO_CONNECTION_PROPERTY* outputProps[]={&outputProp};
        rt->APOProcess(1,inputProps,1,outputProps);
        if(outputProp.u32BufferFlags!=BUFFER_VALID||outputProp.u32ValidFrameCount!=2){
            std::puts("FAIL: output flags");return 12;
        }
        for(int i=0;i<4;i++){
            if(std::fabs(output[i]-input[i])>0.000001f){
                std::puts("FAIL: passthrough samples");return 13;
            }
        }
        inputProp.u32BufferFlags=BUFFER_SILENT;
        outputProp.u32BufferFlags=BUFFER_INVALID;
        rt->APOProcess(1,inputProps,1,outputProps);
        if(outputProp.u32BufferFlags!=BUFFER_SILENT){
            std::puts("FAIL: silence propagation");return 14;
        }
        config->UnlockForProcess();
        rt->Release();
        config->Release();
        media->Release();
        apo->Release();
        factory->Release();
    }
    // Probe is memory-only and must record actual calls for the isolated
    // capture APO. This is a synthetic in-process test, NOT audiodg proof.
    bool probeOk=false;
    for(const wchar_t* prefix : {L"Global",L"Local"}) {
        wchar_t name[100]{};
        swprintf_s(name,L"%s\\AuralWeaveAPO.Trace.%lu",prefix,GetCurrentProcessId());
        HANDLE file=OpenFileMappingW(FILE_MAP_READ,FALSE,name);
        if(!file) continue;
        auto* view=static_cast<const BYTE*>(MapViewOfFile(
            file,FILE_MAP_READ,0,0,48));
        if(view) {
            const DWORD* header=reinterpret_cast<const DWORD*>(view);
            const LONG64* count=reinterpret_cast<const LONG64*>(view+16);
            probeOk=(header[0]==0x50574141 && header[1]==1 &&
                     header[2]==GetCurrentProcessId() &&
                     count[0]==1 && count[1]==1 && count[2]==2 &&
                     count[3]==2);
            UnmapViewOfFile(view);
        }
        CloseHandle(file);
        break;
    }
    const bool ok=unload()==S_OK;
    FreeLibrary(dll);
    if(!probeOk) {
        std::puts("FAIL: isolated capture synthetic runtime counters");
        return 16;
    }
    std::puts("PASS: isolated capture Initialize/Lock/APOProcess shared counters");
    std::puts(ok?"PASS: all four APO COM classes (legacy + isolated), format, lock, RT passthrough, silence and unload":
                 "FAIL: COM lifetime");
    return ok?0:15;
}