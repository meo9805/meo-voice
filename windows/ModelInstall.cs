using System;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Security.Cryptography;
using System.Threading;
using System.Threading.Tasks;

static class ModelInstall
{
    const string Archive="MeoVoice-SenseVoiceSmall-int8-20240717-r1.zip";
    const long Size=196271583;
    const string Expected="9EFBC2921B758A3979489238F8F63AB802E19671089441C6DD1936BA6D629ECE";
    static readonly HttpClient Client=new(new HttpClientHandler{AllowAutoRedirect=false,UseCookies=false}){Timeout=TimeSpan.FromMinutes(2)};
    public static async Task Ensure(string root,IProgress<int> progress,CancellationToken ct){
        string folder=Path.Combine(root,"sensevoice-int8-r1");
        foreach(string path in new[]{Path.Combine(AppContext.BaseDirectory,"models"),folder}){
            if(!Directory.Exists(path))continue;
            try{LocalEngine.Verify(path);LocalEngine.ModelRoot=path;return;}
            catch(Exception e) when(e is IOException or InvalidDataException){}
        }
        Directory.CreateDirectory(root);
        string part=Path.Combine(root,Archive+".part");
        string temp=folder+"-"+Guid.NewGuid().ToString("N");
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeout.CancelAfter(TimeSpan.FromMinutes(20));
        ct=timeout.Token;progress.Report(0);
        try {
            await using var f=new FileStream(part,FileMode.OpenOrCreate,FileAccess.ReadWrite,FileShare.None,131072,true);
            if(f.Length>Size)f.SetLength(0);
            byte[] buf=new byte[131072];
            for(int attempt=0;attempt<4;attempt++){
                try{
                    if(f.Length<Size){
                        f.Position=f.Length;
                        using var request=new HttpRequestMessage(HttpMethod.Get,"https://"+(attempt%2==0?"get":"updates")+".alonglight.com/meo-voice/windows/x64/"+Archive);
                        if(f.Length>0)request.Headers.Range=new(f.Length,null);
                        using var response=await Client.SendAsync(request,HttpCompletionOption.ResponseHeadersRead,ct);
                        response.EnsureSuccessStatusCode();
                        if(response.StatusCode==HttpStatusCode.OK){f.SetLength(0);f.Position=0;}
                        else if(response.Content.Headers.ContentRange?.From!=f.Length)throw new InvalidDataException();
                        await using var stream=await response.Content.ReadAsStreamAsync(ct);
                        int count,percent=-1;
                        while((count=await stream.ReadAsync(buf,ct).AsTask().WaitAsync(TimeSpan.FromSeconds(30),ct))!=0){
                            if(f.Length+count>Size)throw new InvalidDataException();
                            await f.WriteAsync(buf.AsMemory(0,count),ct);
                            int n=(int)(100*f.Length/Size);
                            if(n!=percent){percent=n;progress.Report(n);}
                        }
                    }
                    if(f.Length<Size)throw new IOException("incomplete");
                    f.Position=0;
                    if(Convert.ToHexString(await SHA256.HashDataAsync(f,ct))!=Expected){f.SetLength(0);throw new InvalidDataException();}
                    break;
                }catch(Exception e)when(attempt<3&&!ct.IsCancellationRequested&&e is IOException or InvalidDataException or TimeoutException or HttpRequestException or OperationCanceledException){
                    await Task.Delay(750,ct);
                }
            }
            f.Position=0;progress.Report(100);
            ZipFile.ExtractToDirectory(f,temp);
            string staged=Path.Combine(temp,"models");
            LocalEngine.Verify(staged);ct.ThrowIfCancellationRequested();
            if(Directory.Exists(folder))Directory.Move(folder,folder+".invalid-"+Guid.NewGuid().ToString("N"));
            Directory.Move(staged,folder);LocalEngine.ModelRoot=folder;
        }finally{if(Directory.Exists(temp))Directory.Delete(temp,true);}
        try{File.Delete(part);}catch(IOException){}
    }
}

sealed partial class Studio
{
    bool preparing;
    int modelPercent=-1;
    string modelError="";
    readonly CancellationTokenSource closing=new();
    async Task EnsureReady(){
        if(ready||preparing)return;
        preparing=true;modelPercent=-1;modelError="";Push();
        var root=test ? FileAt("model-cache") : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"MeoVoice","Models");
        try{
            var progress=new Progress<int>(v=>{
                if(!preparing||closing.IsCancellationRequested)return;
                modelPercent=v;Send(new{modelPercent});
            });
            await Task.Run(async ()=>{
                await ModelInstall.Ensure(root,progress,closing.Token);
                engine.Prepare(cfg.Language);
            });
            if(closing.IsCancellationRequested)return;
            ready=true;keys.Connect();
        }catch(Exception e){
            modelError="模型未就绪，请检查网络和磁盘空间后重试，或使用完整离线包。";
            if(test)throw new InvalidDataException("model preparation",e);
        }finally{preparing=false;if(!closing.IsCancellationRequested)Push();}
    }
}
