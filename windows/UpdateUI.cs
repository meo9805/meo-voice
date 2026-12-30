using System;
using System.IO;
using System.Windows;
using System.Threading.Tasks;
using System.Windows.Threading;
using System.Linq;
using System.Text.Json;

sealed partial class Studio {
    bool checking;
    string updateMessage="";
    Updates.Release? pending;
    readonly DispatcherTimer checkTimer=new(){Interval=TimeSpan.FromHours(24)};
    async Task CheckUpdates(bool automatic=false){
        if(checking||test||active||enrolling)return;
        checking=true;updateMessage="正在检查更新…";Push();
        try{
            pending=await Updates.Latest();
            updateMessage=pending==null?"已是最新版本":"发现新版本 "+Updates.Describe(pending);
            if(!automatic)Notify(updateMessage);
            else if(pending!=null && cfg.UpdateChecks)tray.ShowBalloonTip(5000,Title,updateMessage+"，在设置 → 关于中安装。",System.Windows.Forms.ToolTipIcon.Info);
        }catch{updateMessage="无法检查更新，请稍后重试";if(!automatic)Notify(updateMessage);}
        finally{checking=false;Push();}
    }
    async Task InstallUpdate(){
        if(test||checking||active||enrolling||pending is not {} r)return;
        checking=true;updateMessage="正在下载…";Push();
        try{
            int percent=-1;
            var folder=await Updates.Download(r,new Progress<int>(p=>{
                if(checking && p!=percent){percent=p; updateMessage=p==100?"正在验证更新…":"下载中 "+p+"%";Push();}
            }));
            Updates.Activate(folder,r);
            if(active||enrolling){updateMessage="更新已就绪，下次打开时生效";return;}
            Updates.Start(folder);
            quitting=true;Application.Current.Shutdown();
        }catch{updateMessage="更新未完成，请重试。当前版本仍可使用。";Notify(updateMessage);}
        finally{checking=false;if(!quitting)Push();}
    }
    static async Task ProbeUpdate(){
        var file=Path.Combine(AppContext.BaseDirectory,"update-test.txt");
        try{
            var release=await Updates.Latest()??throw new InvalidDataException("expected a newer version");
            var root=Path.Combine(AppContext.BaseDirectory,"QA-Versions");
            var dir=await Updates.Download(release,null,root);
            var envelope=File.ReadAllBytes(Path.Combine(dir,"release.json"));
            if(Updates.Verify(envelope,Version.Parse(release.Version))!=null)throw new Exception("downgrade allowed");
            var data=JsonDocument.Parse(envelope).RootElement;
            var sig=data.GetProperty("signature").GetBytesFromBase64();sig[0]^=1;
            try{Updates.Verify(JsonSerializer.SerializeToUtf8Bytes(new {data=data.GetProperty("data").GetString(),signature=sig}),Updates.Current);throw new Exception("bad signature accepted");}
            catch(InvalidDataException){}
            Updates.Activate(dir,release,root);
            if(!Updates.Follow(root,true))throw new Exception("pointer invalid");
            Updates.Start(dir,true);
            var ok=Path.Combine(dir,"updated.txt");
            for(int i=0;i<100&&!File.Exists(ok);i++)await Task.Delay(250);
            if(!File.Exists(ok)||File.ReadAllText(ok)!=release.Version)throw new Exception("child did not verify");
            File.WriteAllText(file,"PASS "+Updates.Current+" -> "+release.Version+" signed download, hash, install, launch, models, tamper + downgrade protection");
        }catch(Exception ex){File.WriteAllText(file,ex.GetType().Name+" "+ex.Message);}
    }
}
