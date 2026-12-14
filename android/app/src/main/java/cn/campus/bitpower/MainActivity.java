package cn.campus.bitpower;

import android.app.*;
import android.os.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.webkit.*;
import android.view.*;
import android.widget.Toast;
import org.json.*;
import java.io.*;

public class MainActivity extends Activity {
    WebView web;
    Engine engine;
    volatile boolean gone;
    static final String ROOT="https://bitpower.invalid/";
    @Override public void onCreate(Bundle b){
        super.onCreate(b);engine=Engine.get(this);
        web=new WebView(this);web.setWebChromeClient(new WebChromeClient(){
            @Override public boolean onJsConfirm(WebView view,String url,String message,JsResult result){
                if(gone||!url.startsWith(ROOT)){result.cancel();return true;}
                new AlertDialog.Builder(MainActivity.this).setTitle("北理充电").setMessage(message)
                  .setPositiveButton("确定",(d,w)->result.confirm()).setNegativeButton("取消",(d,w)->result.cancel())
                  .setOnCancelListener(d->result.cancel()).show();
                return true;
            }
        });
        WebSettings opts=web.getSettings();
        opts.setJavaScriptEnabled(true);opts.setAllowFileAccess(false);opts.setAllowContentAccess(false);
        opts.setCacheMode(WebSettings.LOAD_NO_CACHE);opts.setDomStorageEnabled(false);
        opts.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        web.setWebViewClient(new WebViewClient(){
            @Override public boolean shouldOverrideUrlLoading(WebView v,WebResourceRequest r){return true;}
            @Override public WebResourceResponse shouldInterceptRequest(WebView v,WebResourceRequest req){
                String url=req.getUrl().toString();
                if(url.startsWith(ROOT)){
                    String path=url.substring(ROOT.length());
                    if(path.matches("index[.]html|ui[.]css|theme[.]css|app[.]js|logo[.]svg|campus[.]svg")){
                        String type=path.endsWith(".html")?"text/html":path.endsWith(".js")?"text/javascript":path.endsWith(".css")?"text/css":"image/svg+xml";
                        try{return new WebResourceResponse(type,"UTF-8",getAssets().open(path));}catch(Exception ignored){}
                    }
                }
                return new WebResourceResponse("text/plain","UTF-8",new ByteArrayInputStream(new byte[0]));
            }
        });
        web.addJavascriptInterface(new Bridge(),"BitNative");
        setContentView(web);web.loadUrl(ROOT+"index.html");
    }
    void toast(String s){Toast.makeText(this,s,Toast.LENGTH_LONG).show();}
    void open(String url,int calledAt){
        if(!url.matches(Jump.WX))return;
        runOnUiThread(()->{
            if(gone||!foreground||calledAt!=resumeVersion)return;
            try{startActivity(new Intent(Intent.ACTION_VIEW,Uri.parse(url)).setPackage("com.tencent.mm"));}
            catch(Exception e){toast("未能打开微信，请检查微信安装和登录状态");}
        });
    }
    void copyLink(String url){
        if(!url.matches(Jump.LIST))return;
        runOnUiThread(()->{
            ClipData clip=ClipData.newPlainText("车充安常用设备",url);
            PersistableBundle extra=new PersistableBundle();
            extra.putBoolean("android.content.extra.IS_SENSITIVE",true);clip.getDescription().setExtras(extra);
            getSystemService(ClipboardManager.class).setPrimaryClip(clip);
        });
    }
    void answer(int id,JSONObject data){
        String s="window.receive("+id+","+data.toString().replace("\u2028","\\u2028").replace("\u2029","\\u2029")+")";
        runOnUiThread(()->{if(!gone)web.evaluateJavascript(s,null);});
    }
    void authorize(String page){
        if(!MobileFeishu.safePage(page))return;
        runOnUiThread(()->{
            if(gone)return;
            try{startActivity(new Intent(Intent.ACTION_VIEW,Uri.parse(page)));}
            catch(Exception unavailable){toast("未找到可打开飞书授权页的应用");}
        });
    }
    void assistantSettings(){
        runOnUiThread(()->{
            if(gone)return;
            try{startActivity(new Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS));}
            catch(Exception unavailable){toast("请在系统无障碍设置找到「北理充电 · 只读助手」");}
        });
    }
    volatile int resumeVersion;
    volatile boolean foreground;
    void options(){
        runOnUiThread(()->{
            if(gone)return;
            try{startActivity(new Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,Uri.parse("package:"+getPackageName())));}
            catch(Exception unavailable){toast("请从系统设置打开北理充电的权限与电池设置");}
        });
    }
    void notificationPermission(){
        runOnUiThread(()->{
            if(gone)return;
            if(Build.VERSION.SDK_INT>=33&&checkSelfPermission("android.permission.POST_NOTIFICATIONS")!=PackageManager.PERMISSION_GRANTED)
                requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"},72);
            else options();
        });
    }
    @Override public void onRequestPermissionsResult(int request,String[] permissions,int[] results){
        super.onRequestPermissionsResult(request,permissions,results);
        if(request==72&&results.length>0&&results[0]==PackageManager.PERMISSION_GRANTED){
            Engine.worker.execute(()->{
                if(engine.running&&!engine.feishu()){engine.next=0;engine.last=0;engine.tick(false);}
            });
        }else if(request==72)toast("系统未允许通知，可在设置里重新开启");
    }
    void enableWatch(){
        runOnUiThread(()->{
            if(gone)return;
            try{
                if(Build.VERSION.SDK_INT>=33&&checkSelfPermission("android.permission.POST_NOTIFICATIONS")!=PackageManager.PERMISSION_GRANTED)
                    requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"},72);
                Housekeeping.start(this,engine);
            }catch(Exception ex){toast("未能启动监测，请在前台重新启动");}
        });
    }
    public class Bridge {
        @JavascriptInterface public void call(int id,String cmd,String raw){
            if(raw==null||raw.length()>8192||gone)return;
            if("stop".equals(cmd)){engine.running=false;stopService(new Intent(MainActivity.this,WatchService.class));}
            final int calledAt=resumeVersion;
            Engine.worker.execute(()->{
                String notice="";boolean bad=false;
                try{
                    JSONObject data=new JSONObject(raw);
                    switch(cmd){
                        case "state":
                            if(engine.feishu()&&engine.inbox.pending())engine.inbox.authorizationStep();
                            break;
                        case "authorize":
                            if(!engine.feishu()||!engine.bot.has("homeChat"))throw new MobileFeishu.Problem("此设备还未配置群问答");
                            authorize(engine.inbox.begin(engine.bot.getString("homeChat")));break;
                        case "disconnect":
                            engine.inbox.reset();notice="本机已移除问答授权";break;
                        case "wxOwner":notice=engine.setOwnLink(data.getString("url"));break;
                        case "wechatHome":
                            runOnUiThread(()->{try{
                                if(gone||!foreground||calledAt!=resumeVersion)return;
                                Intent launch=getPackageManager().getLaunchIntentForPackage("com.tencent.mm");
                                if(launch==null)throw new IllegalStateException();
                                startActivity(launch);
                            }catch(Exception e){toast("请在手机微信中打开车充安服务号");}});break;
                        case "discover":notice=engine.discover();break;
                        case "follow":notice=engine.follow(data.getString("id"),data.getBoolean("add"));break;
                        case "assist":assistantSettings();break;
                        case "botHelp":authorize("https://open.feishu.cn/document/client-docs/bot-v3/add-custom-bot?lang=zh-CN");break;
                        case "goFeishu":
                            runOnUiThread(()->{
                                try{
                                    Intent target=getPackageManager().getLaunchIntentForPackage(PageAssistant.LARK);
                                    if(target==null)throw new IllegalStateException();
                                    startActivity(target);
                                }catch(Exception e){toast("未找到飞书，请在飞书群设置里添加自定义机器人");}
                            });break;
                        case "replyNow":
                            notice=engine.ask(null,Engine.now());break;
                        case "options":options();break;
                        case "restart":
                            if(engine.running){Housekeeping.schedule(engine.app,true);enableWatch();notice="正在恢复手机监测";}
                            break;
                        case "refresh":
                            notice=engine.scan(false);
                            break;
                        case "test":
                            if(!engine.feishu()&&!LocalAlerts.allowed(engine.app)){
                                notificationPermission();notice="请允许系统通知后再点测试";
                            }else notice=engine.scan(true);
                            break;
                        case "save":
                            engine.settings(data);notice=engine.feishu()?"已保存，提醒发到飞书":"已保存，使用本机通知";
                            if(!engine.feishu()&&!LocalAlerts.allowed(engine.app))notificationPermission();
                            break;

                        case "start":
                            if(engine.feishu()&&!engine.bot.has("hook")){notice="请先设置飞书机器人";bad=true;break;}
                            if(!engine.running){
                                engine.prev=new JSONObject();engine.setWatch(true);
                                engine.log("手机监测已启动","手机联网时自动监测，可在通知中暂停");enableWatch();
                            }
                            notice="已开启监测";break;
                        case "stop":engine.setWatch(false);engine.log("监测已暂停","自动提醒和群问答均已暂停");notice="已暂停监测和问答";break;
                        case "open":
                            if(!gone&&foreground&&calledAt==resumeVersion){
                                String siteId=data.getString("id");
                                if(!Campus.contains(engine.cfg.getJSONArray("ids"),siteId))throw new IllegalArgumentException();
                                open(engine.resolve(siteId,new Jump(),data.optBoolean("fresh")),calledAt);
                            }
                            break;
                        case "copy":
                            if(engine.launchLink().isEmpty())throw new IllegalStateException();
                            copyLink(engine.launchLink());notice="原链接已复制，请在微信中打开";break;
                        default:throw new IllegalArgumentException();
                    }
                }catch(Exception e){
                    bad=true;
                    notice=e instanceof MobileFeishu.Problem?e.getMessage():
                       "open".equals(cmd)?"本次未取得设备入口，请刷新后再试":
                       "discover".equals(cmd)?"校内列表暂时无法刷新，请检查网络":
                       "save".equals(cmd)?"请核对时间、设备与飞书地址":"暂时无法完成，请检查网络和配对状态";
                }
                engine.listeners();
                try{answer(id,engine.state().put("notice",notice).put("bad",bad));}
                catch(Exception ignored){answer(id,new JSONObject());}
            });
        }
    }
    @Override protected void onPause(){
        foreground=false;resumeVersion++;super.onPause();
    }
    @Override protected void onResume(){
        super.onResume();foreground=true;resumeVersion++;
        if(engine!=null&&engine.running&&!engine.foreground){
            Housekeeping.schedule(engine.app,true);Housekeeping.start(this,engine);
        }
        if(web!=null)web.evaluateJavascript("if(window.resumeView)window.resumeView()",null);
    }
    @Override public void onBackPressed(){
        web.evaluateJavascript("window.backView&&window.backView()",res->{if(!"true".equals(res))moveTaskToBack(true);});
    }
    @Override protected void onDestroy(){
        gone=true;web.removeJavascriptInterface("BitNative");web.destroy();super.onDestroy();
    }
}
