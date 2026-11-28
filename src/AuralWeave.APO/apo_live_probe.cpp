// Read-only WASAPI capture diagnostics using the real Line In endpoint.
//
// The test copies captured float32 samples through our *actual* APO COM
// implementation, created in this probe process. It does NOT attach our APO
// to the Windows audio engine, change a device, output audio or save samples.
// This is a safe staging test before Microsoft-supported INF deployment.
#define NOMINMAX
#include <windows.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <audioenginebaseapo.h>
#include <audiomediatype.h>
#include <ks.h>
#include <ksmedia.h>
#include <wrl/client.h>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <cwchar>
#include <string>
#include <vector>
#include <algorithm>
#include <limits>

using Microsoft::WRL::ComPtr;
constexpr CLSID kCaptureClsid={0xe47aa197,0x5291,0x473d,{0x98,0x5c,0x92,0x21,0xe4,0xaa,0x63,0x81}};
using FactoryFn=HRESULT (__stdcall*)(REFCLSID,REFIID,void**);
struct Level {
    double energy{};
    float peak{};
    unsigned long long samples{};
    unsigned long long validFrames{};
    unsigned long long silentFrames{};
    void Add(const float* samplesIn,UINT32 frames,UINT32 channels,bool silent) noexcept {
        if(silent) {silentFrames+=frames;return;}
        validFrames+=frames;
        for(size_t i=0;i<static_cast<size_t>(frames)*channels;++i){
            float v=samplesIn[i];
            if(!std::isfinite(v))v=0;
            energy+=static_cast<double>(v)*v;
            peak=std::max(peak,std::abs(v));
            ++samples;
        }
    }
    [[nodiscard]] double Rms() const noexcept {
        return samples ? std::sqrt(energy/static_cast<double>(samples)) : 0.0;
    }
};
bool FloatFormat(const WAVEFORMATEX* format,UINT32& channelMask) {
    channelMask=0;
    if(format->wFormatTag==WAVE_FORMAT_IEEE_FLOAT && format->wBitsPerSample==32)
        return true;
    if(format->wFormatTag!=WAVE_FORMAT_EXTENSIBLE ||
       format->cbSize<sizeof(WAVEFORMATEXTENSIBLE)-sizeof(WAVEFORMATEX))
        return false;
    const auto* extended=reinterpret_cast<const WAVEFORMATEXTENSIBLE*>(format);
    channelMask=extended->dwChannelMask;
    return extended->SubFormat==KSDATAFORMAT_SUBTYPE_IEEE_FLOAT &&
           format->wBitsPerSample==32 && extended->Samples.wValidBitsPerSample==32;
}
void Failure(const char* label,HRESULT hr) {
    std::printf("FAIL %s HRESULT=0x%08lx\n",label,
                static_cast<unsigned long>(hr));
}
int wmain(int argc,wchar_t** argv) {
    if(argc!=3||wcscmp(argv[1],L"--device-id")!=0) {
        std::puts("Usage: AuralWeaveAPOLiveProbe.exe --device-id \"{0.0.1.00000000}.{DEVICE-GUID}\"");
        std::puts("Only 2 seconds of level diagnostics; no output, recording, or endpoint changes.");
        return 2;
    }
    const wchar_t* id=argv[2];
    if(_wcsnicmp(id,L"SWD\\MMDEVAPI\\",13)==0)id+=13;
    if(wcsncmp(id,L"{0.0.1.00000000}.",17)!=0) {
        std::puts("FAIL: only an explicitly selected Windows capture endpoint ID is accepted");
        return 3;
    }
    HRESULT hr=CoInitializeEx(nullptr,COINIT_MULTITHREADED);
    if(FAILED(hr)){Failure("CoInitializeEx",hr);return 4;}
    int result=0;
    do {
        ComPtr<IMMDeviceEnumerator> enumerator;
        hr=CoCreateInstance(__uuidof(MMDeviceEnumerator),nullptr,CLSCTX_ALL,
                            IID_PPV_ARGS(&enumerator));
        if(FAILED(hr)){Failure("MMDeviceEnumerator",hr);result=5;break;}
        ComPtr<IMMDevice> device;
        hr=enumerator->GetDevice(id,&device);
        if(FAILED(hr)){Failure("GetDevice",hr);result=6;break;}
        DWORD state{};
        hr=device->GetState(&state);
        if(FAILED(hr)||!(state&DEVICE_STATE_ACTIVE)) {
            std::puts("FAIL: capture endpoint not active");result=7;break;
        }
        ComPtr<IAudioClient> client;
        hr=device->Activate(__uuidof(IAudioClient),CLSCTX_ALL,nullptr,
                            reinterpret_cast<void**>(client.GetAddressOf()));
        if(FAILED(hr)){Failure("Activate IAudioClient",hr);result=8;break;}
        WAVEFORMATEX* mix=nullptr;
        hr=client->GetMixFormat(&mix);
        if(FAILED(hr)||!mix){Failure("GetMixFormat",hr);result=9;break;}
        UINT32 channelMask=0;
        const bool supported=FloatFormat(mix,channelMask) &&
                             mix->nChannels>0 && mix->nChannels<=32 &&
                             mix->nSamplesPerSec>=8000 && mix->nSamplesPerSec<=384000;
        if(!supported) {
            std::printf("SKIP: unsupported shared capture format: tag=%u, %u bits, %u channels, %u Hz\n",
                mix->wFormatTag,mix->wBitsPerSample,mix->nChannels,mix->nSamplesPerSec);
            CoTaskMemFree(mix);result=10;break;
        }
        const UINT32 channels=mix->nChannels;
        const UINT32 rate=mix->nSamplesPerSec;
        hr=client->Initialize(AUDCLNT_SHAREMODE_SHARED,0,5000000,0,mix,nullptr);
        if(FAILED(hr)){
            Failure("Initialize capture client",hr);
            if(hr==AUDCLNT_E_DEVICE_IN_USE)
                std::puts("BLOCKED: the selected endpoint is in use (possibly exclusive mode). Close the owning application yourself before retrying; this tool never stops applications or changes audio settings.");
            CoTaskMemFree(mix);result=11;break;}
        UINT32 bufferFrames{};
        hr=client->GetBufferSize(&bufferFrames);
        if(FAILED(hr)||!bufferFrames){Failure("GetBufferSize",hr);
                                    CoTaskMemFree(mix);result=12;break;}
        // All allocations and host initialization occur before streaming.
        std::vector<float> buffer(bufferFrames*static_cast<size_t>(channels),0.0f);
        std::vector<float> output(buffer.size(),0.0f);

        HMODULE library=LoadLibraryW(L"AuralWeaveAPO.dll");
        if(!library){std::puts("FAIL: cannot load AuralWeaveAPO.dll from the same folder");
                     CoTaskMemFree(mix);result=13;break;}
        const auto getFactory=reinterpret_cast<FactoryFn>(
            GetProcAddress(library,"DllGetClassObject"));
        ComPtr<IClassFactory> factory;
        ComPtr<IAudioProcessingObject> apo;
        ComPtr<IAudioProcessingObjectConfiguration> config;
        ComPtr<IAudioProcessingObjectRT> rt;
        ComPtr<IAudioMediaType> media;
        bool locked=false;
        do {
            if(!getFactory){std::puts("FAIL: missing APO COM export");result=14;break;}
            hr=getFactory(kCaptureClsid,IID_PPV_ARGS(&factory));
            if(FAILED(hr)){Failure("APO factory",hr);result=15;break;}
            hr=factory->CreateInstance(nullptr,IID_PPV_ARGS(&apo));
            if(FAILED(hr)){Failure("APO instance",hr);result=16;break;}
            hr=apo.As(&config);
            if(FAILED(hr)){Failure("APO configuration",hr);result=17;break;}
            hr=apo.As(&rt);
            if(FAILED(hr)){Failure("APO processing",hr);result=18;break;}
            APOInitBaseStruct init{sizeof(APOInitBaseStruct),kCaptureClsid};
            hr=apo->Initialize(sizeof(init),reinterpret_cast<BYTE*>(&init));
            if(FAILED(hr)){Failure("APO Initialize",hr);result=19;break;}
            UNCOMPRESSEDAUDIOFORMAT uncompressed{
                KSDATAFORMAT_SUBTYPE_IEEE_FLOAT,channels,4,32,
                static_cast<float>(rate),channelMask
            };
            hr=CreateAudioMediaTypeFromUncompressedAudioFormat(&uncompressed,&media);
            if(FAILED(hr)){Failure("CreateAudioMediaType",hr);result=20;break;}
            APO_CONNECTION_DESCRIPTOR input{
                APO_CONNECTION_BUFFER_TYPE_EXTERNAL,
                reinterpret_cast<UINT_PTR>(buffer.data()),
                bufferFrames,media.Get(),APO_CONNECTION_DESCRIPTOR_SIGNATURE
            };
            APO_CONNECTION_DESCRIPTOR target{
                APO_CONNECTION_BUFFER_TYPE_EXTERNAL,
                reinterpret_cast<UINT_PTR>(output.data()),
                bufferFrames,media.Get(),APO_CONNECTION_DESCRIPTOR_SIGNATURE
            };
            APO_CONNECTION_DESCRIPTOR* inputs[]{&input};
            APO_CONNECTION_DESCRIPTOR* outputs[]{&target};
            hr=config->LockForProcess(1,inputs,1,outputs);
            if(FAILED(hr)){Failure("APO LockForProcess",hr);result=21;break;}
            locked=true;
            ComPtr<IAudioCaptureClient> capture;
            hr=client->GetService(IID_PPV_ARGS(&capture));
            if(FAILED(hr)){Failure("IAudioCaptureClient",hr);result=22;break;}
            hr=client->Start();
            if(FAILED(hr)){Failure("IAudioClient Start",hr);result=23;break;}
            Level before,after;
            UINT64 packets=0;
            const ULONGLONG started=GetTickCount64();
            bool loopError=false;
            while(GetTickCount64()-started<2000) {
                UINT32 available=0;
                hr=capture->GetNextPacketSize(&available);
                if(FAILED(hr)){Failure("GetNextPacketSize",hr);loopError=true;break;}
                if(!available){Sleep(10);continue;}
                while(available) {
                    BYTE* raw=nullptr;
                    UINT32 frames=0;
                    DWORD flags=0;
                    hr=capture->GetBuffer(&raw,&frames,&flags,nullptr,nullptr);
                    if(FAILED(hr)){Failure("GetBuffer",hr);loopError=true;break;}
                    if(frames>bufferFrames){std::puts("FAIL: audio packet bigger than negotiated buffer");
                                           loopError=true;capture->ReleaseBuffer(frames);break;}
                    const bool silent=(flags&AUDCLNT_BUFFERFLAGS_SILENT)!=0;
                    if(!silent)std::memcpy(buffer.data(),raw,
                                           frames*static_cast<size_t>(channels)*sizeof(float));
                    APO_CONNECTION_PROPERTY inProp{
                        reinterpret_cast<UINT_PTR>(buffer.data()),frames,
                        silent?BUFFER_SILENT:BUFFER_VALID,APO_CONNECTION_PROPERTY_SIGNATURE
                    };
                    APO_CONNECTION_PROPERTY outProp{
                        reinterpret_cast<UINT_PTR>(output.data()),0,
                        BUFFER_INVALID,APO_CONNECTION_PROPERTY_SIGNATURE
                    };
                    APO_CONNECTION_PROPERTY* inPtr[]{&inProp};
                    APO_CONNECTION_PROPERTY* outPtr[]{&outProp};
                    before.Add(buffer.data(),frames,channels,silent);
                    rt->APOProcess(1,inPtr,1,outPtr);
                    if(outProp.u32ValidFrameCount!=frames ||
                       outProp.u32BufferFlags!=(silent?BUFFER_SILENT:BUFFER_VALID)) {
                        std::puts("FAIL: APO frame/flag mismatch");
                        loopError=true;
                    } else {
                        after.Add(output.data(),frames,channels,silent);
                    }
                    ++packets;
                    hr=capture->ReleaseBuffer(frames);
                    if(FAILED(hr)){Failure("ReleaseBuffer",hr);loopError=true;break;}
                    if(loopError)break;
                    hr=capture->GetNextPacketSize(&available);
                    if(FAILED(hr)){Failure("GetNextPacketSize",hr);loopError=true;break;}
                }
                if(loopError)break;
            }
            client->Stop();
            if(loopError){result=24;break;}
            std::printf("PASS: 2s WASAPI capture from selected input -> APO COM -> dry-run DSP, not audiodg injection\n");
            std::printf("format=%u Hz, channels=%u, packets=%llu, frames=%llu, silent_frames=%llu\n",
                        rate,channels,static_cast<unsigned long long>(packets),
                        before.validFrames,before.silentFrames);
            std::printf("input RMS=%.8f peak=%.8f; APO RMS=%.8f peak=%.8f\n",
                        before.Rms(),before.peak,after.Rms(),after.peak);
            if(before.validFrames==0 || before.peak < 0.000001f)
                std::puts("INCONCLUSIVE AUDIO: no non-zero input observed; streaming and APO processing were exercised, but no meaningful source signal was verified.");
            else if(std::abs(after.Rms()-before.Rms())>0.0000001)
                std::puts("NOTE: current APO filter configuration alters the stream.");
            else
                std::puts("NOTE: current APO filter configuration is passthrough; equal levels expected.");
        } while(false);
        if(locked)config->UnlockForProcess();
        rt.Reset();config.Reset();apo.Reset();factory.Reset();media.Reset();
        FreeLibrary(library);
        CoTaskMemFree(mix);
    }while(false);
    CoUninitialize();
    return result;
}