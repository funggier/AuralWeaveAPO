// COM activation and synthetic DSP validation of separately registered APOs.
// Runs in this process, not audiodg.exe; never opens a device, saves or plays audio.
#define NOMINMAX
#include <windows.h>
#include <audioenginebaseapo.h>
#include <audiomediatype.h>
#include <ks.h>
#include <ksmedia.h>
#include <array>
#include <cmath>
#include <cstdio>
#include <initializer_list>
#include <numbers>

constexpr CLSID kCapture={0xe47aa197,0x5291,0x473d,{0x98,0x5c,0x92,0x21,0xe4,0xaa,0x63,0x81}};
constexpr CLSID kRender={0x4d805e1c,0x63a6,0x4e5c,{0xa7,0x36,0xfa,0xb6,0x6f,0x33,0x94,0x91}};

int wmain(){
    const HRESULT started=CoInitializeEx(nullptr,COINIT_MULTITHREADED);
    if(FAILED(started)){
        std::printf("FAIL: CoInitializeEx (0x%08lx)\n",static_cast<unsigned long>(started));
        return 2;
    }
    int failed=0;
    for(const CLSID& clsid:{kCapture,kRender}){
        IAudioProcessingObject* apo=nullptr;
        HRESULT hr=CoCreateInstance(clsid,nullptr,CLSCTX_INPROC_SERVER,
            __uuidof(IAudioProcessingObject),reinterpret_cast<void**>(&apo));
        if(FAILED(hr)||!apo){
            std::printf("FAIL: registered CoCreateInstance 0x%08lx\n",
                        static_cast<unsigned long>(hr));
            failed=3;break;
        }
        APO_REG_PROPERTIES* properties=nullptr;
        hr=apo->GetRegistrationProperties(&properties);
        if(FAILED(hr)||!properties||properties->clsid!=clsid ||
           properties->u32NumAPOInterfaces!=1 ||
           properties->iidAPOInterfaceList[0]!=__uuidof(IAudioProcessingObject)){
            std::puts("FAIL: registered APO metadata");failed=4;
        }
        if(properties)CoTaskMemFree(properties);
        if(failed){apo->Release();break;}
        IAudioSystemEffects2* effects2=nullptr;
        hr=apo->QueryInterface(__uuidof(IAudioSystemEffects2),
                               reinterpret_cast<void**>(&effects2));
        if(FAILED(hr) || !effects2){
            std::puts("FAIL: Windows 10 IAudioSystemEffects2 COM interface");
            apo->Release();
            failed=11;break;
        }
        LPGUID effectIds=nullptr;
        UINT effectCount=999;
        hr=effects2->GetEffectsList(&effectIds,&effectCount,nullptr);
        if(FAILED(hr) || effectCount!=0 || effectIds!=nullptr){
            std::puts("FAIL: uninitialized APO must report no active effects");
            if(effectIds)CoTaskMemFree(effectIds);
            effects2->Release();apo->Release();
            failed=12;break;
        }
        effects2->Release();
        APOInitBaseStruct init{sizeof(APOInitBaseStruct),clsid};
        hr=apo->Initialize(sizeof(init),reinterpret_cast<BYTE*>(&init));
        if(FAILED(hr)){
            std::printf("FAIL: APO initialize 0x%08lx\n",static_cast<unsigned long>(hr));
            apo->Release();failed=5;break;
        }
        IAudioProcessingObjectConfiguration* config=nullptr;
        IAudioProcessingObjectRT* rt=nullptr;
        hr=apo->QueryInterface(__uuidof(IAudioProcessingObjectConfiguration),
                               reinterpret_cast<void**>(&config));
        if(SUCCEEDED(hr))
            hr=apo->QueryInterface(__uuidof(IAudioProcessingObjectRT),
                                   reinterpret_cast<void**>(&rt));
        if(FAILED(hr)||!config||!rt){
            std::puts("FAIL: config/RT interface");
            if(rt)rt->Release();
            if(config)config->Release();
            apo->Release();
            failed=6;break;
        }
        UNCOMPRESSEDAUDIOFORMAT fmt{
            KSDATAFORMAT_SUBTYPE_IEEE_FLOAT,2,4,32,48000.0f,KSAUDIO_SPEAKER_STEREO
        };
        IAudioMediaType* type=nullptr;
        hr=CreateAudioMediaTypeFromUncompressedAudioFormat(&fmt,&type);
        if(FAILED(hr)||!type){
            std::puts("FAIL: 48k stereo media type");
            rt->Release();config->Release();apo->Release();
            failed=7;break;
        }
        constexpr unsigned frames=512;
        alignas(16) std::array<float,frames*2> in{};
        alignas(16) std::array<float,frames*2> out{};
        for(unsigned i=0;i<frames;++i){
            const float t=static_cast<float>(i)/48000.0f;
            const float v=0.15f*std::sin(2.0f*std::numbers::pi_v<float>*440.0f*t);
            in[i*2]=v;
            in[i*2+1]=-v;
        }
        APO_CONNECTION_DESCRIPTOR di{
            APO_CONNECTION_BUFFER_TYPE_EXTERNAL,reinterpret_cast<UINT_PTR>(in.data()),
            frames,type,APO_CONNECTION_DESCRIPTOR_SIGNATURE
        };
        APO_CONNECTION_DESCRIPTOR dout{
            APO_CONNECTION_BUFFER_TYPE_EXTERNAL,reinterpret_cast<UINT_PTR>(out.data()),
            frames,type,APO_CONNECTION_DESCRIPTOR_SIGNATURE
        };
        APO_CONNECTION_DESCRIPTOR* inputs[]{&di};
        APO_CONNECTION_DESCRIPTOR* outputs[]{&dout};
        hr=config->LockForProcess(1,inputs,1,outputs);
        if(FAILED(hr)){
            std::printf("FAIL: LockForProcess 0x%08lx\n",static_cast<unsigned long>(hr));
            type->Release();rt->Release();config->Release();apo->Release();
            failed=8;break;
        }
        APO_CONNECTION_PROPERTY pi{
            reinterpret_cast<UINT_PTR>(in.data()),frames,
            BUFFER_VALID,APO_CONNECTION_PROPERTY_SIGNATURE
        };
        APO_CONNECTION_PROPERTY po{
            reinterpret_cast<UINT_PTR>(out.data()),0,
            BUFFER_INVALID,APO_CONNECTION_PROPERTY_SIGNATURE
        };
        APO_CONNECTION_PROPERTY* pis[]{&pi};
        APO_CONNECTION_PROPERTY* pos[]{&po};
        rt->APOProcess(1,pis,1,pos);
        if(po.u32BufferFlags!=BUFFER_VALID||po.u32ValidFrameCount!=frames){
            std::puts("FAIL: processed sample count/flag");failed=9;
        }
        float inputPeak=0.0f,outputPeak=0.0f;
        for(size_t i=0;i<in.size();++i){
            if(!std::isfinite(out[i])){failed=10;break;}
            inputPeak=std::max(inputPeak,std::abs(in[i]));
            outputPeak=std::max(outputPeak,std::abs(out[i]));
        }
        config->UnlockForProcess();
        type->Release();rt->Release();config->Release();apo->Release();
        if(failed){
            std::puts("FAIL: synthetic output contained non-finite samples");
            break;
        }
        std::printf("PASS: %s COM APO DSP processed %u synthetic stereo frames; peak input=%.6f, output=%.6f\n",
                    clsid==kCapture?"Capture":"Render",frames,inputPeak,outputPeak);
    }
    CoUninitialize();
    if(!failed)std::puts("PASS: registered COM factories, initialization, lock, real-time processing");
    std::puts("NOTE: this does NOT prove audiodg.exe or the original Line In endpoint uses the APO.");
    return failed;
}