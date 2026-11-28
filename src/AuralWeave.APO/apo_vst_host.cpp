// Separate VST2/VST3 process for AuralWeaveAPO exploration.
// This executable is NOT loaded into audiodg.exe and is NOT yet connected
// to the Windows APO processing graph. It is deliberately a probe only.
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <auralweave/vst2_plugin.hpp>
#include <auralweave/vst_plugin.hpp>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cwchar>
#include <stdexcept>
#include <string>
#include <vector>

namespace {
bool elevated() noexcept {
    HANDLE token{};
    if(!OpenProcessToken(GetCurrentProcess(),TOKEN_QUERY,&token))return true;
    TOKEN_ELEVATION info{};
    DWORD written{};
    const BOOL ok=GetTokenInformation(token,TokenElevation,&info,sizeof(info),&written);
    CloseHandle(token);
    return !ok || info.TokenIsElevated!=0;
}
bool valid_extension(const std::wstring& path,const wchar_t* extension) {
    const std::wstring suffix=extension;
    if(path.size()<suffix.size())return false;
    return _wcsicmp(path.c_str()+path.size()-suffix.size(),suffix.c_str())==0;
}
}
int wmain(int argc,wchar_t** argv) {
    if(argc==2 && wcscmp(argv[1],L"--info")==0) {
        std::puts("AuralWeaveAPO isolated VST probe host (not an APO live-audio host)");
        std::puts("VST2/VST3 source: original AuralWeave.Native plugin loaders");
        std::puts("No plugin or audio device is opened with --info.");
        return 0;
    }
    if(argc!=3 || wcscmp(argv[1],L"--probe")!=0) {
        std::puts("Usage: AuralWeaveAPOVstHost.exe --info");
        std::puts("or: --probe <ABSOLUTE-x64-VST2-DLL-or-VST3-binary>");
        return 2;
    }
    if(elevated()){
        std::puts("BLOCKED: external VST DLL must NOT run as administrator.");
        std::puts("Start the VST host with a standard non-elevated Windows token.");
        return 3;
    }
    const std::wstring path=argv[2];
    if(path.size()<3 || path[1]!=L':' || path[2]!=L'\\' ||
       (path.size()>32767) || (!valid_extension(path,L".dll") &&
                                !valid_extension(path,L".vst3"))) {
        std::puts("FAIL: full absolute local VST2 DLL or VST3 module path required.");
        return 4;
    }
    try {
        auralweave::VstPluginHandle plugin;
        if(valid_extension(path,L".vst3"))
            plugin=auralweave::load_vst3(path.c_str(),48000);
        else
            plugin=auralweave::Vst2Plugin::load(path.c_str(),48000);
        if(!plugin){std::puts("FAIL: VST plugin load returned null.");return 5;}
        constexpr std::size_t frames=480;
        constexpr std::size_t channels=2;
        std::vector<float> pcm(frames*channels);
        float max_output=0;
        for(unsigned block=0;block<25;++block) {
            for(std::size_t i=0;i<frames;++i){
                const float phase=static_cast<float>(block*frames+i)*0.05f;
                const float value=0.10f*std::sin(phase);
                pcm[2*i]=value;
                pcm[2*i+1]=value;
            }
            plugin->process(pcm.data(),frames,static_cast<std::uint16_t>(channels));
            for(float sample:pcm){
                if(!std::isfinite(sample)) {
                    plugin->close();
                    std::puts("FAIL: non-finite VST processing output.");
                    return 6;
                }
                max_output=std::max(max_output,std::abs(sample));
            }
        }
        plugin->close();
        std::printf("PASS: isolated plugin processed 25 stereo blocks at 48000 Hz, peak=%.5f\n",max_output);
        std::puts("NOTE: no Windows audio device was modified, no APO driver attached.");
        return 0;
    }catch(const std::exception& e) {
        std::printf("FAIL: VST host exception: %s\n",e.what());
        return 7;
    }catch(...){
        std::puts("FAIL: unexpected native VST host exception.");
        return 8;
    }
}