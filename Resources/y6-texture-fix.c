#define COBJMACROS
#include <windows.h>
#include <d3d11.h>
#include <stdio.h>
#include <stdarg.h>
static FILE *logfile;
static void logmsg(const char *fmt,...){ if(!logfile) logfile=fopen("y6-d3d-probe.log","a");if(!logfile)return;va_list a;va_start(a,fmt);vfprintf(logfile,fmt,a);va_end(a);fflush(logfile);}
static HRESULT (WINAPI *realcreate)(IDXGIAdapter*,D3D_DRIVER_TYPE,HMODULE,UINT,const D3D_FEATURE_LEVEL*,UINT,UINT,const DXGI_SWAP_CHAIN_DESC*,IDXGISwapChain**,ID3D11Device**,D3D_FEATURE_LEVEL*,ID3D11DeviceContext**);
static HRESULT (WINAPI *realtex)(ID3D11Device*,const D3D11_TEXTURE2D_DESC*,const D3D11_SUBRESOURCE_DATA*,ID3D11Texture2D**);
static HRESULT WINAPI hooktex(ID3D11Device*d,const D3D11_TEXTURE2D_DESC*desc,const D3D11_SUBRESOURCE_DATA*data,ID3D11Texture2D**out){
 D3D11_TEXTURE2D_DESC mod=*desc;char env[8]={0};GetEnvironmentVariableA("Y6_CLAMP_SAMPLES",env,8);
 if(desc->SampleDesc.Count==8 && env[0]!='0'){mod.SampleDesc.Count=4;logmsg("CLAMP samples 8 -> 4\n");}
 HRESULT hr=realtex(d,&mod,data,out);if(FAILED(hr)||desc->SampleDesc.Count>1)logmsg("Texture2D %ux%u fmt=%u samples=%u quality=%u bind=%x misc=%x hr=%08lx out=%p\n",desc->Width,desc->Height,desc->Format,desc->SampleDesc.Count,desc->SampleDesc.Quality,desc->BindFlags,desc->MiscFlags,hr,out?*out:0);return hr;
}
static HRESULT WINAPI hookcreate(IDXGIAdapter*a,D3D_DRIVER_TYPE t,HMODULE sw,UINT flags,const D3D_FEATURE_LEVEL*levels,UINT n,UINT sdk,const DXGI_SWAP_CHAIN_DESC*desc,IDXGISwapChain**swap,ID3D11Device**dev,D3D_FEATURE_LEVEL*fl,ID3D11DeviceContext**ctx){
 HRESULT hr=realcreate(a,t,sw,flags,levels,n,sdk,desc,swap,dev,fl,ctx);logmsg("CreateDeviceAndSwapChain hr=%08lx device=%p\n",hr,dev?*dev:0);
 if(SUCCEEDED(hr)&&dev&&*dev){void**v=*(void***)*dev;DWORD old;if(v[5]==(void*)hooktex)return hr;realtex=(void*)v[5];VirtualProtect(&v[5],sizeof(void*),PAGE_EXECUTE_READWRITE,&old);v[5]=(void*)hooktex;VirtualProtect(&v[5],sizeof(void*),old,&old);}return hr;
}
static LONG CALLBACK exception_handler(EXCEPTION_POINTERS*p){if(p->ExceptionRecord->ExceptionCode==EXCEPTION_ACCESS_VIOLATION){unsigned char*b=(void*)p->ContextRecord->Rip;logmsg("EXCEPTION rip=%p rcx=%llx rax=%llx rsp=%llx bytes:",b,p->ContextRecord->Rcx,p->ContextRecord->Rax,p->ContextRecord->Rsp);for(int i=0;i<24;i++)logmsg(" %02x",b[i]);logmsg("\n");void*bt[32];USHORT n=CaptureStackBackTrace(0,32,bt,0);for(int i=0;i<n;i++)logmsg("frame %d %p\n",i,bt[i]);}return EXCEPTION_CONTINUE_SEARCH;}
static void install(void){BYTE*b=(void*)GetModuleHandleW(NULL);IMAGE_NT_HEADERS*nt=(void*)(b+((IMAGE_DOS_HEADER*)b)->e_lfanew);IMAGE_IMPORT_DESCRIPTOR*id=(void*)(b+nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT].VirtualAddress);
 for(;id->Name;id++)if(!_stricmp((char*)b+id->Name,"d3d11.dll")){IMAGE_THUNK_DATA*names=(void*)(b+id->OriginalFirstThunk),*iat=(void*)(b+id->FirstThunk);for(;names->u1.AddressOfData;names++,iat++){if(IMAGE_SNAP_BY_ORDINAL(names->u1.Ordinal))continue;IMAGE_IMPORT_BY_NAME*n=(void*)(b+names->u1.AddressOfData);if(!strcmp((char*)n->Name,"D3D11CreateDeviceAndSwapChain")){DWORD old;realcreate=(void*)iat->u1.Function;VirtualProtect(iat,sizeof(*iat),PAGE_READWRITE,&old);iat->u1.Function=(ULONG_PTR)hookcreate;VirtualProtect(iat,sizeof(*iat),old,&old);logmsg("Installed graphics probe, base=%p real=%p\n",b,realcreate);}}}AddVectoredExceptionHandler(1,exception_handler);}
__declspec(dllexport) HRESULT WINAPI DirectInput8Create(HINSTANCE h,DWORD v,REFIID riid,LPVOID*out,LPUNKNOWN outer){static HRESULT(WINAPI*fn)(HINSTANCE,DWORD,REFIID,LPVOID*,LPUNKNOWN);if(!fn){char path[MAX_PATH];GetSystemDirectoryA(path,MAX_PATH);strcat(path,"\\dinput8.dll");HMODULE m=LoadLibraryA(path);fn=(void*)GetProcAddress(m,"DirectInput8Create");}if(fn==(void*)DirectInput8Create){logmsg("ERROR: input forwarder recursion prevented\n");return E_FAIL;}return fn?fn(h,v,riid,out,outer):E_FAIL;}
BOOL WINAPI DllMain(HINSTANCE h,DWORD reason,LPVOID x){if(reason==DLL_PROCESS_ATTACH){DisableThreadLibraryCalls(h);install();}return TRUE;}
