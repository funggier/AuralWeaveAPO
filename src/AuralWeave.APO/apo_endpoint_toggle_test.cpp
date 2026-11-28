// Explicit per-device APO toggle integration test. No audio stream is opened.
// Uses a genuine IMMDevice identity through an artificial single-device
// IMMDeviceCollection so APOInitSystemEffects2 follows the same endpoint-ID path
// as Windows Audio Engine would use. Does NOT inject into audiodg.exe.
#define NOMINMAX
#include <windows.h>
#include <mmdeviceapi.h>
#include <audioenginebaseapo.h>
#include <audiomediatype.h>
#include <ks.h>
#include <ksmedia.h>
#include <atomic>
#include <array>
#include <cmath>
#include <cstdio>
#include <cwchar>

constexpr CLSID kCapture={0xe47aa197,0x5291,0x473d,{0x98,0x5c,0x92,0x21,0xe4,0xaa,0x63,0x81}};

class SingleDeviceCollection final:public IMMDeviceCollection {
public:
    explicit SingleDeviceCollection(IMMDevice* device):device_(device) {
        device_->AddRef();
    }
    ~SingleDeviceCollection() {device_->Release();}
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid,void** out) override {
        if(!out)return E_POINTER;
        *out=nullptr;
        if(iid!=IID_IUnknown && iid!=__uuidof(IMMDeviceCollection))return E_NOINTERFACE;
        *out=static_cast<IMMDeviceCollection*>(this);
        AddRef();
        return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef() override{return ++refs_;}
    ULONG STDMETHODCALLTYPE Release() override{
        const ULONG n=--refs_;
        if(!n)delete this;
        return n;
    }
    HRESULT STDMETHODCALLTYPE GetCount(UINT* count) override {
        if(!count)return E_POINTER;
        *count=1;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE Item(UINT index,IMMDevice** output) override {
        if(!output)return E_POINTER;
        *output=nullptr;
        if(index!=0)return E_INVALIDARG;
        *output=device_;
        device_->AddRef();
        return S_OK;
    }
private:
    std::atomic<ULONG> refs_{1};
    IMMDevice* device_;
};
int wmain(int argc,wchar_t** argv){
    if(argc!=3){
        std::puts("Usage: AuralWeaveAPOEndpointToggleTests.exe <MMDevice endpoint-id> <expected-gain-factor>");
        std::puts("Example: ... {0.0.1.00000000}.{GUID} 2.0");
        return 2;
    }
    const wchar_t* id=argv[1];
    if(_wcsnicmp(id,L"SWD\\MMDEVAPI\\",13)==0)id+=13;
    if(wcsncmp(id,L"{0.0.1.00000000}.",17)!=0){
        std::puts("FAIL: this diagnostic only accepts a capture device");
        return 3;
    }
    wchar_t* end=nullptr;
    const float expected=wcstof(argv[2],&end);
    if(!end || *end || !std::isfinite(expected) || expected<0 || expected>4){
        std::puts("FAIL: expected gain must be in range 0..4");
        return 4;
    }
    HRESULT hr=CoInitializeEx(nullptr,COINIT_MULTITHREADED);
    if(FAILED(hr)){std::puts("FAIL COM initialization");return 5;}
    int result=0;
    IMMDeviceEnumerator* enumerator=nullptr;
    IMMDevice* endpoint=nullptr;
    IAudioProcessingObject* apo=nullptr;
    IAudioProcessingObjectConfiguration* config=nullptr;
    IAudioProcessingObjectRT* rt=nullptr;
    IAudioMediaType* media=nullptr;
    SingleDeviceCollection* collection=nullptr;
    bool locked=false;
    do{
        hr=CoCreateInstance(__uuidof(MMDeviceEnumerator),nullptr,CLSCTX_ALL,
                            IID_PPV_ARGS(&enumerator));
        if(FAILED(hr)){result=6;break;}
        hr=enumerator->GetDevice(id,&endpoint);
        if(FAILED(hr)){result=7;break;}
        collection=new SingleDeviceCollection(endpoint);
        hr=CoCreateInstance(kCapture,nullptr,CLSCTX_INPROC_SERVER,
                            IID_PPV_ARGS(&apo));
        if(FAILED(hr)){result=8;break;}
        APOInitSystemEffects2 init{};
        init.APOInit.cbSize=sizeof(init);
        init.APOInit.clsid=kCapture;
        init.pDeviceCollection=collection;
        hr=apo->Initialize(sizeof(init),reinterpret_cast<BYTE*>(&init));
        if(FAILED(hr)){result=9;break;}
        // Exercise the Windows 10 effect-discovery interface with the
        // exact Windows MMDevice identity, not just a base APO init.
        IAudioSystemEffects2* effects2=nullptr;
        hr=apo->QueryInterface(__uuidof(IAudioSystemEffects2),
                               reinterpret_cast<void**>(&effects2));
        if(FAILED(hr)||!effects2){result=16;break;}
        LPGUID effectTypes=nullptr;
        UINT effectCount=0;
        const HRESULT effectHr=effects2->GetEffectsList(&effectTypes,
                                                       &effectCount,nullptr);
        if(effectTypes)CoTaskMemFree(effectTypes);
        effects2->Release();
        if(FAILED(effectHr) || effectCount>3){result=17;break;}
        hr=apo->QueryInterface(__uuidof(IAudioProcessingObjectConfiguration),
                               reinterpret_cast<void**>(&config));
        if(FAILED(hr)){result=10;break;}
        hr=apo->QueryInterface(__uuidof(IAudioProcessingObjectRT),
                               reinterpret_cast<void**>(&rt));
        if(FAILED(hr)){result=11;break;}
        UNCOMPRESSEDAUDIOFORMAT format{
            KSDATAFORMAT_SUBTYPE_IEEE_FLOAT,2,4,32,48000.0f,KSAUDIO_SPEAKER_STEREO
        };
        hr=CreateAudioMediaTypeFromUncompressedAudioFormat(&format,&media);
        if(FAILED(hr)){result=12;break;}
        alignas(16) float input[4]={0.2f,-0.2f,0.1f,-0.1f};
        alignas(16) float output[4]{};
        APO_CONNECTION_DESCRIPTOR in{
            APO_CONNECTION_BUFFER_TYPE_EXTERNAL,reinterpret_cast<UINT_PTR>(input),
            2,media,APO_CONNECTION_DESCRIPTOR_SIGNATURE
        };
        APO_CONNECTION_DESCRIPTOR out{
            APO_CONNECTION_BUFFER_TYPE_EXTERNAL,reinterpret_cast<UINT_PTR>(output),
            2,media,APO_CONNECTION_DESCRIPTOR_SIGNATURE
        };
        APO_CONNECTION_DESCRIPTOR* inList[]{&in};
        APO_CONNECTION_DESCRIPTOR* outList[]{&out};
        hr=config->LockForProcess(1,inList,1,outList);
        if(FAILED(hr)){result=13;break;}
        locked=true;
        APO_CONNECTION_PROPERTY inputProperty{
            reinterpret_cast<UINT_PTR>(input),2,BUFFER_VALID,APO_CONNECTION_PROPERTY_SIGNATURE
        };
        APO_CONNECTION_PROPERTY outputProperty{
            reinterpret_cast<UINT_PTR>(output),0,BUFFER_INVALID,APO_CONNECTION_PROPERTY_SIGNATURE
        };
        APO_CONNECTION_PROPERTY* ips[]{&inputProperty};
        APO_CONNECTION_PROPERTY* ops[]{&outputProperty};
        rt->APOProcess(1,ips,1,ops);
        if(outputProperty.u32BufferFlags!=BUFFER_VALID||
           outputProperty.u32ValidFrameCount!=2){result=14;break;}
        for(unsigned i=0;i<4;++i){
            if(std::abs(output[i]-input[i]*expected)>0.00002f){
                std::printf("FAIL: per-device toggle: expected gain %.2f, got %.5f on sample %u\n",
                             expected,output[i],i);
                result=15;break;
            }
        }
        if(result)break;
        std::printf("PASS: device-specific APOInitSystemEffects2 preference, output factor=%.2f\n",
                    expected);
    }while(false);
    if(locked)config->UnlockForProcess();
    if(media)media->Release();
    if(rt)rt->Release();
    if(config)config->Release();
    if(apo)apo->Release();
    if(collection)collection->Release();
    if(endpoint)endpoint->Release();
    if(enumerator)enumerator->Release();
    CoUninitialize();
    if(result)std::printf("TOGGLE TEST FAILED at stage %d (HRESULT 0x%08lx)\n",result,
                           static_cast<unsigned long>(hr));
    else std::puts("NOTE: no audio device processed or changed. Test runs in this process, not audiodg.exe.");
    return result;
}