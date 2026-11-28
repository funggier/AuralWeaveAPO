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

constexpr CLSID capture = {0xe47aa197,0x5291,0x473d,{0x98,0x5c,0x92,0x21,0xe4,0xaa,0x63,0x81}};
constexpr CLSID render = {0x4d805e1c,0x63a6,0x4e5c,{0xa7,0x36,0xfa,0xb6,0x6f,0x33,0x94,0x91}};
using GetClassFn = HRESULT (__stdcall*)(REFCLSID,REFIID,void**);
using CanUnloadFn = HRESULT (__stdcall*)();

int main() {
    HMODULE dll=LoadLibraryW(L"AuralWeaveAPO.dll");
    if(!dll){std::puts("FAIL: LoadLibrary");return 1;}
    auto create=reinterpret_cast<GetClassFn>(GetProcAddress(dll,"DllGetClassObject"));
    auto unload=reinterpret_cast<CanUnloadFn>(GetProcAddress(dll,"DllCanUnloadNow"));
    if(!create||!unload){std::puts("FAIL: COM exports");return 2;}
    for(const CLSID& clsid : {capture,render}) {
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
    const bool ok=unload()==S_OK;
    FreeLibrary(dll);
    std::puts(ok?"PASS: both APO COM classes, format, lock, RT passthrough, silence and unload":
                 "FAIL: COM lifetime");
    return ok?0:15;
}