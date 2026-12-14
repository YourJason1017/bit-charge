package cn.campus.bitpower;

import android.content.*;
import android.os.Build;
import android.security.keystore.*;
import javax.crypto.*;
import javax.crypto.spec.*;
import java.security.*;
import java.util.*;
import java.util.concurrent.*;
import java.io.*;
import org.json.*;

final class Engine {
    static final ScheduledExecutorService worker=Executors.newSingleThreadScheduledExecutor();
    static final String WATCH="phoneWatchV2";
    final MobileFeishu inbox;
    volatile boolean foreground=false;
    volatile long heartbeat=0,serviceBeat=0;
    volatile boolean starting=false;
    static final String KEY="beili-charging-secret-v1";
    static Engine instance;
    final Context app;
    final SharedPreferences prefs;
    final JSONArray sites;
    JSONArray directory=new JSONArray();
    long foundAt=0;
    JSONObject cfg,prev,bot,rows=new JSONObject();
    private String ownLink="";
    String launchLink(){return personal?bot.optString("link"):ownLink;}
    String setOwnLink(String input)throws Exception{
        if(personal)throw new IllegalArgumentException();
        String link=input.trim().replaceFirst("^http://","https://").replaceFirst("#(?:wechat_redirect)?$","");
        if(link.isEmpty()){
            prefs.edit().remove("wxOwner").apply();ownLink="";return "本机已移除微信入口";
        }
        if(!link.matches(Jump.LIST))throw new MobileFeishu.Problem("请复制自己在车充安服务号打开的「常用设备」完整链接");
        try{
            String checked=new Jump().resolve(link,sites.getJSONObject(0));
            if(!checked.matches(Jump.WX))throw new IOException();
        }catch(Exception failed){throw new MobileFeishu.Problem("暂时无法验证入口，请检查网络和链接，原设置未改变");}
        seal("wxOwner",new JSONObject().put("url",link));
        ownLink=link;
        return "微信入口已保存，点「进微信」即可直达设备";
    }
    boolean personal;
    boolean feishu(){return cfg.optBoolean("feishu",bot.has("hook"));}
    long networkTTL(){return Math.max(120,cfg.optInt("interval",60)*2L+20);}
    JSONObject liveRows(long t){
        return at<=0||t<at||t-at>networkTTL()?new JSONObject():rows;
    }
    JSONArray events;
    volatile long at=0,next=0,last=0;
    volatile boolean running=false,busy=false;
    int failures=0;
    String error="",pushError="";
    volatile String summary="等待查询";
    static synchronized Engine get(Context context){
        if(instance==null){
            try{instance=new Engine(context.getApplicationContext());}
            catch(Exception e){throw new IllegalStateException("本地数据不可用",e);}
        }
        return instance;
    }
    static long now(){return System.currentTimeMillis()/1000;}
    Engine(Context context)throws Exception{
        app=context;prefs=app.getSharedPreferences("watch",Context.MODE_PRIVATE);
        personal=false;
        if(!personal&&prefs.contains("wxOwner"))try{
            String candidate=readSealed("wxOwner").optString("url");
            if(candidate.matches(Jump.LIST))ownLink=candidate;
        }catch(Exception ignored){}
        sites=new JSONArray(Feed.read(app.getAssets().open("stations.json")));
        JSONArray ids=new JSONArray();
        for(int i=0;i<sites.length();i++)ids.put(sites.getJSONObject(i).getString("id"));
        JSONObject defaults=new JSONObject().put("from","23:00").put("to","07:00").put("interval",60).put("ids",ids);
        cfg=new JSONObject(prefs.getString("cfg",defaults.toString()));
        JSONArray savedExtra=new JSONArray(prefs.getString("nearby","[]"));
        for(int i=0;i<savedExtra.length()&&i<150;i++){
            JSONObject s=savedExtra.optJSONObject(i);
            if(s!=null&&Campus.extra(s)&&Campus.campus(s.optString("full"))&&s.optString("id").matches("n[0-9a-f]{20}")&&s.optString("hash").matches("[a-f0-9]{64}")
                &&s.optString("id").equals("n"+s.optString("hash").substring(0,20))&&Campus.byId(sites,s.getString("id"))==null)
                sites.put(Campus.metadata(s));
        }
        JSONArray active=new JSONArray(),stored=cfg.optJSONArray("ids");
        if(stored!=null)for(int i=0;i<stored.length();i++){
            String item=stored.optString(i);
            if(Campus.byId(sites,item)!=null&&!Campus.contains(active,item))active.put(item);
        }
        cfg.put("ids",active.length()==0?ids:active);
        prev=new JSONObject(prefs.getString("prev","{}"));
        for(Iterator<String> it=prev.keys();it.hasNext();){
            String id=it.next();
            if(!"_day".equals(id)&&!Campus.contains(cfg.getJSONArray("ids"),id))it.remove();
        }
        // 4.5 stored short-lived page readings and opt-ins. Keep recipients, links and watch settings.
        cfg.remove("wechat");
        prefs.edit().remove("verifiedPorts").remove("lastMini").remove("autoSync")
            .remove("openingGrants").remove("openingPrompted").apply();
        events=new JSONArray(prefs.getString("events","[]"));
        save();
        bot=new JSONObject();
        if(prefs.contains("secure")){
            try{bot=readBot();}catch(Exception e){pushError="无法解锁飞书设置，请重新绑定";}
        }
        personal=bot.has("link")&&bot.has("homeChat");
        if(!cfg.has("feishu"))cfg.put("feishu",bot.has("hook")||prefs.contains("secure"));
        running=prefs.getBoolean(WATCH,false)&&(!feishu()||bot.has("hook"));
        JSONObject state=null;
        try{if(prefs.contains("inbox"))state=readSealed("inbox");}catch(Exception ignored){}
        inbox=new MobileFeishu(new MobileFeishu.Port(){
            @Override public long now(){return Engine.now();}
            @Override public void persist(JSONObject state)throws Exception{
                seal("inbox",state);
                if(state.has("validated"))prefs.edit().putBoolean("groupChanged",!state.optBoolean("validated")).apply();
            }
            @Override public JSONObject request(String url,String body,String auth)throws Exception{return MobileFeishu.https(url,body,auth);}
            @Override public JSONArray stations(){return sites;}
            @Override public boolean command(String input)throws Exception{return campusCommand(input);}
            @Override public boolean send(JSONArray selected)throws Exception{return answer(selected);}
            @Override public boolean enabled(){return running&&feishu()&&bot.has("homeChat");}
        },state);
        if(state==null&&prefs.contains("inbox"))inbox.status="问答授权无法解锁，请重新连接";
        heartbeat=prefs.getLong("heartbeat",0);listeners();
    }
    SecretKey key()throws Exception{
        KeyStore store=KeyStore.getInstance("AndroidKeyStore");store.load(null);
        if(store.containsAlias(KEY))return (SecretKey)store.getKey(KEY,null);
        KeyGenerator g=KeyGenerator.getInstance("AES","AndroidKeyStore");
        g.init(new KeyGenParameterSpec.Builder(KEY,KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT)
             .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build());
        return g.generateKey();
    }
    void saveBot(JSONObject value)throws Exception{
        if(!value.optString("hook").matches(Feed.HOOK))throw new IOException();
        seal("secure",value);
        bot=readBot();personal=bot.has("homeChat")&&bot.has("link");pushError="";
    }
    void seal(String name,JSONObject value)throws Exception{
        Cipher c=Cipher.getInstance("AES/GCM/NoPadding");c.init(Cipher.ENCRYPT_MODE,key());
        if(!name.equals("secure"))c.updateAAD(Feed.bytes(name));
        String record=Base64.getEncoder().encodeToString(c.getIV())+"."+Base64.getEncoder().encodeToString(c.doFinal(Feed.bytes(value.toString())));
        if(!prefs.edit().putString(name,record).commit())throw new IOException();
    }
    JSONObject readBot()throws Exception{return readSealed("secure");}
    JSONObject readSealed(String name)throws Exception{
        String[] parts=prefs.getString(name,"").split("[.]");
        Cipher c=Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.DECRYPT_MODE,key(),new GCMParameterSpec(128,Base64.getDecoder().decode(parts[0])));
        if(!name.equals("secure"))c.updateAAD(Feed.bytes(name));
        return new JSONObject(new String(c.doFinal(Base64.getDecoder().decode(parts[1])),"UTF-8"));
    }
    JSONObject station(String id)throws Exception{
        for(int i=0;i<sites.length();i++){
            JSONObject s=sites.getJSONObject(i);
            if(s.getString("id").equals(id))return s;
        }
        throw new IllegalArgumentException();
    }
    void save() {
        JSONArray keep=new JSONArray();
        for(int i=0;i<sites.length();i++)if(Campus.extra(sites.optJSONObject(i)))keep.put(sites.optJSONObject(i));
        prefs.edit().putString("nearby",keep.toString()).putString("cfg",cfg.toString()).putString("events",events.toString()).putString("prev",prev.toString()).apply();
    }
    void log(String title,String detail)throws Exception{
        JSONArray arr=new JSONArray().put(new JSONObject().put("time",now()).put("title",title).put("text",detail));
        for(int i=0;i<events.length()&&i<39;i++)arr.put(events.get(i));
        events=arr;save();
    }
    String discover()throws Exception{
        JSONObject body=Feed.request(Feed.NEAR,Feed.AREA,true);
        JSONArray items=Campus.discover(body,sites);
        directory=items;foundAt=now();
        try{rows=Feed.parse(body,sites);at=foundAt;error="";}catch(Exception ignored){}
        return "已找到 "+items.length()+" 台校内设备";
    }
    String follow(String id,boolean add)throws Exception{
        JSONArray old=cfg.getJSONArray("ids"),ids=new JSONArray();
        if(Campus.contains(old,id)==add)return add?"已在监测列表中":"未关注这台设备";
        JSONObject item=Campus.byId(directory,id);
        if(add&&(item==null||now()<foundAt||now()-foundAt>180))throw new MobileFeishu.Problem("请先刷新附近列表");
        if(!add&&old.length()==1)throw new MobileFeishu.Problem("请至少保留一台设备");
        for(int i=0;i<old.length();i++)if(!id.equals(old.getString(i)))ids.put(old.getString(i));
        JSONObject site=Campus.byId(sites,id);
        if(add){
            if(site==null){site=Campus.metadata(item);sites.put(site);}
            ids.put(id);
            if("online".equals(item.optString("status"))){
                JSONObject v=new JSONObject().put("status","online").put("total",item.getInt("total")).put("free",item.getInt("free"));
                if(at==foundAt)rows.put(id,v);
            }else if(at==foundAt)rows.put(id,new JSONObject().put("status","offline"));
        }else if(site!=null&&Campus.extra(site)){
            for(int i=sites.length()-1;i>=0;i--)if(id.equals(sites.getJSONObject(i).getString("id")))sites.remove(i);
            rows.remove(id);
        }
        cfg.put("ids",ids);prev.remove(id);save();next=0;
        return (add?"已关注":"已移除")+" · "+(site==null?"设备":site.optString("name"));
    }
    boolean campusCommand(String input)throws Exception{
        if(!running||!feishu()||!inbox.active()||!bot.has("hook"))return false;
        String cmd=Campus.command(input);
        if(cmd.isEmpty())return false;
        boolean add=cmd.startsWith("添加");
        String key=cmd.substring(2).trim(),msg;
        JSONArray matched=new JSONArray();
        try{
            discover();
            JSONArray matches=Campus.match(directory,key);
            if(add&&matches.length()==1&&Campus.normalize(key).length()>=2){
                JSONObject x=matches.getJSONObject(0);
                String result=follow(x.getString("id"),true);
                matched.put(station(x.getString("id")));
                msg=Feed.PREFIX+" · "+result+"\n"+x.getString("name")+"  "+
                    ("offline".equals(x.getString("status"))?"当前离线，已纳入监测，上线后再核实。":x.getInt("free")+"/"+x.getInt("total")+" 个空位，已纳入监测。");
            }else{
                msg=Campus.describe(matches,cfg.getJSONArray("ids"),add);
                for(int i=0;i<matches.length()&&i<16;i++){
                    String id=matches.getJSONObject(i).getString("id");
                    if(Campus.contains(cfg.getJSONArray("ids"),id))matched.put(station(id));
                }
            }
        }catch(Exception unavailable){msg=Feed.PREFIX+" · 附近设备\n暂时无法核实设备，请稍后在「找桩」刷新。";}
        if(!running)return false;
        JSONObject target=new JSONObject().put("hook",bot.getString("hook")).put("secret",bot.optString("secret"));
        boolean personalLinks=matched.length()>0&&!prefs.getBoolean("groupChanged",false)&&inbox.state.optBoolean("validated",false);
        Feed.post(personalLinks?bot:target,msg,personalLinks?forMessage(rows,matched):Collections.emptyMap());
        log(add?"处理飞书添加请求":"已回答附近查询",msg);
        return true;
    }
    void settings(JSONObject data)throws Exception{
        String from=data.getString("from"),to=data.getString("to"),time="(?:[01][0-9]|2[0-3]):[0-5][0-9]";
        int sec=data.getInt("interval");
        JSONArray ids=data.getJSONArray("ids");
        if(!from.matches(time)||!to.matches(time)||!Arrays.asList(60,120,300,600).contains(sec)||ids.length()==0)throw new IllegalArgumentException();
        Set<String> names=new HashSet<>();
        for(int i=0;i<ids.length();i++){String id=ids.getString(i);station(id);if(!names.add(id))throw new IllegalArgumentException();}
        boolean useFeishu=data.optBoolean("feishu",feishu());
        String hook=useFeishu?data.optString("hook").trim():"";
        if(useFeishu&&hook.isEmpty()&&!bot.has("hook"))throw new MobileFeishu.Problem("请先填写自己飞书群的 Webhook，或选择本机通知");
        if(!useFeishu&&inbox.pending()){inbox.clearPending();inbox.save();}
        if(useFeishu!=feishu()){prev=new JSONObject();pushError="";}
        if(!hook.isEmpty()){
            if(!hook.matches(Feed.HOOK))throw new IllegalArgumentException();
            inbox.reset();
            saveBot(new JSONObject().put("hook",hook).put("secret",data.optString("secret").trim()));
            prev=new JSONObject();
        }else if(useFeishu&&!data.optString("secret").trim().isEmpty())throw new MobileFeishu.Problem("更新签名时请一并填写 Webhook");
        if(!from.equals(cfg.optString("from"))||!to.equals(cfg.optString("to")))prev=new JSONObject();
        for(int i=0;i<sites.length();i++){
            String id=sites.getJSONObject(i).getString("id");
            if(!names.contains(id))prev.remove(id);
        }
        cfg=new JSONObject().put("from",from).put("to",to).put("ids",ids).put("interval",sec).put("feishu",useFeishu);
        next=0;save();
    }
    String resolve(String id,Jump session,boolean force)throws Exception{
        JSONObject s=station(id);
        if(!personal)return session.resolve(ownLink,s);
        JSONObject cache=bot.optJSONObject("urls");
        if(cache==null)cache=new JSONObject();
        JSONObject saved=cache.optJSONObject(id);
        if(!force&&saved!=null&&now()>=saved.optLong("at")&&now()-saved.optLong("at")<3600&&saved.optString("url").matches(Jump.WX))return saved.optString("url");
        String url=session.resolve(bot.optString("link"),s);
        cache.put(id,new JSONObject().put("at",now()).put("url",url));bot.put("urls",cache);
        saveBot(bot);return url;
    }
    Map<String,String> forMessage(JSONObject current,JSONArray query)throws Exception{
        Map<String,String> out=new LinkedHashMap<>();
        if(!bot.optString("link").matches(Jump.LIST))return out;
        Jump batch=new Jump();long start=now();
        JSONArray ids=cfg.getJSONArray("ids");
        int n=query==null?ids.length():query.length();
        // Resolve newly followed devices first, including the first push after an upgrade.
        for(int pass=0;pass<2;pass++)for(int i=0;i<n;i++){
            String id=query==null?ids.getString(i):query.getJSONObject(i).getString("id");
            if(id.startsWith("n")!=(pass==0))continue;
            JSONObject item=current.optJSONObject(id);
            if(query==null&&(item==null||item.optInt("free",0)<=0))continue;
            JSONObject site=station(id);
            String label=site.getString("name");
            String key=Feed.deskKey(bot,id);
            if(!key.isEmpty())out.put("@pc:"+label,"station."+id+"."+key);
            JSONObject urls=bot.optJSONObject("urls"),cached=urls==null?null:urls.optJSONObject(id);
            boolean valid=cached!=null&&now()>=cached.optLong("at")&&now()-cached.optLong("at")<3600&&cached.optString("url").matches(Jump.WX);
            if(valid||now()-start<36)try{out.put(label,resolve(id,batch,false));}catch(Exception ignored){}
        }
        return out;
    }
    void setWatch(boolean value)throws Exception{
        if(!prefs.edit().putBoolean(WATCH,value).commit())throw new IOException();
        running=value;listeners();
        if(value){next=0;last=0;}
        Housekeeping.schedule(app,value);
    }
    void tick(boolean fromForeground){
        if(!running)return;
        long t=now();
        if(fromForeground)serviceBeat=t;
        if(t-heartbeat>=55||heartbeat>t){heartbeat=t;prefs.edit().putLong("heartbeat",t).apply();}
        try{
            if(!Feed.quiet(cfg,t)&&t>=next)scan(false);
        }catch(Exception e){next=now()+60;error="本轮监测失败，稍后重试";}
        // A periodic wakeup only scans the operator. Feishu has no timer.
    }
    volatile boolean listening=false;
    void listeners(){
        listening=running&&feishu()&&bot.has("homeChat")&&inbox.active()&&!inbox.pending();
    }
    String ask(String proof,long at){
        String outcome=inbox.askOnce(bot.optString("homeChat"),proof,at);
        listeners();
        return outcome;
    }
    boolean answer(JSONArray selected)throws Exception{
        if(!running||!feishu()||!bot.has("hook"))return false;
        JSONObject fresh;
        try{fresh=Feed.fetch(sites);}
        catch(Exception failure){fresh=new JSONObject();}
        at=fresh.length()>0?now():0;rows=fresh;
        error=at>0?"":"本次未取得空位，已隐藏上次数据";
        JSONObject checked=liveRows(now());
        Map<String,String> links=forMessage(checked,selected);
        String msg=PhoneInbox.answer(selected,liveRows(now()),now());
        if(!running)return false;
        Feed.post(bot,msg,links);
        try{log("已回答飞书提问",msg);}catch(Exception ignored){}
        return true;
    }
    String process(boolean test)throws Exception{
        if(!running&&!test)return "已更新空闲数";
        if(Feed.quiet(cfg,now()))return "免打扰中，未发送";
        long sampled=now();
        JSONObject available=liveRows(sampled);
        List<String> hits=Feed.transitions(cfg,prev,available,sampled);
        if(!test&&hits.isEmpty()){save();return "已更新空闲数";}
        if(!feishu()){
            try{
                if(Feed.quiet(cfg,now())||(!test&&!running))return "未发送";
                String local=Feed.message(cfg,available,sites,sampled,hits,test);
                LocalAlerts.send(app,local,test);
                if(!test)for(String id:hits)prev.put(id,1);
                pushError="";
                log(test?"已发送本机测试":"已发送本机空位提醒",local);
                return "已显示在本机通知栏";
            }catch(Exception failed){
                String reason=LocalAlerts.allowed(app)?"本机通知暂未送达，请检查通知设置":"请在系统设置允许「北理充电」发送空位通知";
                if(!reason.equals(pushError))log("未能显示本机通知",reason);
                pushError=reason;return reason;
            }
        }
        if(!bot.has("hook"))return "请先设置机器人";
        String msg;
        try{
            // A proactive notification is a custom Webhook only. Never spend a group API call.
            // Suppress private links after a failed single-member verification.
            boolean privateLinks=!prefs.getBoolean("groupChanged",false)&&inbox.state.optBoolean("validated",true);
            JSONObject delivery=privateLinks?bot:new JSONObject().put("hook",bot.getString("hook")).put("secret",bot.optString("secret"));
            Map<String,String> links=privateLinks?forMessage(available,null):Collections.emptyMap();
            // Rendering links can take long enough for the count to expire.
            JSONObject ready=liveRows(now());
            hits=Feed.transitions(cfg,prev,ready,now());
            if(!test&&hits.isEmpty()){save();return "已更新空闲数";}
            msg=Feed.message(cfg,ready,sites,now(),hits,test);
            if(Feed.quiet(cfg,now())||(!test&&!running))return "未发送";
            Feed.post(delivery,msg,links);
            pushError="";
            if(!test)for(String id:hits)prev.put(id,1);
            log(test?"测试已提交飞书":"飞书已接收提醒",msg);
            return "飞书已接收，请查看手机";
        }catch(Exception e){
            String detail=e.getMessage();
            String problem=e instanceof MobileFeishu.Problem?detail:detail!=null&&detail.matches("Feishu [0-9]+")?"飞书拒绝消息 "+detail.substring(7):"飞书提交失败，请检查网络与机器人配置";
            if(!pushError.equals(problem))log("推送失败",problem);
            pushError=problem;return pushError;
        }
    }
    String summarize(JSONObject available,long t)throws Exception{
        int total=0,verified=0;
        JSONArray ids=cfg.getJSONArray("ids");
        for(int i=0;i<ids.length();i++){
            JSONObject r=available.optJSONObject(ids.getString(i));
            if(Feed.counted(r)){verified++;total+=r.getInt("free");}
        }
        return verified==0?"暂未核实空位":Feed.clock(t)+" · 已核实 "+verified+" 台，"+total+" 个空位";
    }
    String scan(boolean test)throws Exception{
        if(test&&Feed.quiet(cfg,now()))return "免打扰时段不会发送消息";
        if(!test&&now()-last<8)return "刚刚已查询";
        last=now();busy=true;
        try{
            JSONObject result;
            try{result=Feed.fetch(sites);}
            catch(Exception bad){
                failures++;at=0;rows=new JSONObject();
                error="车充安暂时无法核实，已隐藏旧数据";summary="查询失败，等待重试";
                if(failures==1)log("查询失败","网络或站点异常，未发送新提醒");
                return error;
            }
            rows=result;at=now();failures=0;error="";
            JSONObject available=liveRows(now());
            summary=summarize(available,at);
            return process(test);
        }finally{
            busy=false;next=now()+Math.min(600,cfg.optInt("interval",60)*(1<<Math.min(3,failures)));save();
        }
    }
    JSONObject state()throws Exception{
        long t=now();
        JSONObject live=liveRows(t);
        return new JSONObject().put("sites",sites).put("cfg",cfg).put("rows",live).put("at",at).put("now",t)
          .put("busy",busy).put("running",running).put("quiet",Feed.quiet(cfg,t)).put("platform","android")
          .put("personal",personal).put("hasHook",bot.has("hook")).put("useFeishu",feishu())
          .put("bound",!feishu()||bot.has("hook")).put("hasLink",!launchLink().isEmpty()).put("events",events).put("next",running?next:0)
          .put("foreground",foreground).put("starting",starting).put("heartbeat",heartbeat)
          .put("directory",directory).put("foundAt",foundAt)
          .put("assistant",PageAssistant.ready())
          .put("groupChanged",prefs.getBoolean("groupChanged",false))
          .put("chatReady",feishu()&&bot.has("homeChat")).put("mobileChat",inbox.view())
          .put("alertsAllowed",LocalAlerts.allowed(app))
          .put("error",error).put("pushError",pushError);
    }
}
