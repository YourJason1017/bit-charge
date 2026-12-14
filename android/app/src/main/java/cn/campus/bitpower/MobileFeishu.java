package cn.campus.bitpower;

import java.util.*;
import java.io.*;
import java.net.*;
import javax.net.ssl.HttpsURLConnection;
import org.json.*;

/**
 * Device authorization initiated by the phone owner. Access is read-only, restricted
 * in code to the original private chat. No PC token or Windows dependency.
 */
final class MobileFeishu {
    static final String OPEN="https://open.feishu.cn", ACCOUNTS="https://accounts.feishu.cn";
    static final String REGISTER=ACCOUNTS+"/oauth/v1/app/registration";
    static final String AUTHORIZE=ACCOUNTS+"/oauth/v1/device_authorization";
    static final String TOKEN=OPEN+"/open-apis/authen/v2/oauth/token";
    static final String ME=OPEN+"/open-apis/authen/v1/user_info";
    static final String HISTORY=OPEN+"/open-apis/im/v1/messages";
    static final String CHAT=OPEN+"/open-apis/im/v1/chats/";
    static final String SCOPES="im:message:readonly im:message.group_msg:get_as_user im:chat:read offline_access";
    interface Port {
        long now();
        void persist(JSONObject obj)throws Exception;
        JSONObject request(String url,String body,String auth)throws Exception;
        JSONArray stations();
        boolean send(JSONArray sites)throws Exception;
        boolean command(String input)throws Exception;
        boolean enabled();
    }
    final Port port;
    JSONObject state;
    long lastRequest=0;
    boolean failed=false;
    String status;
    static class Problem extends Exception {
        Problem(String message){super(message);}
    }
    MobileFeishu(Port port,JSONObject value){
        this.port=port;state=value==null?new JSONObject():value;
        status=pending()?"等待飞书授权，请返回后检查":active()?"已授权 · 仅在提问时读群":state.has("client_id")?"请完成飞书读群授权":"未授权 · 可先开启自动提醒";
    }
    boolean active(){return state.optBoolean("active")&&state.has("access_token");}
    boolean pending(){return state.has("device_code");}
    static String form(String... pairs)throws Exception{
        StringBuilder s=new StringBuilder();
        for(int i=0;i<pairs.length;i+=2){
            if(i>0)s.append('&');
            s.append(URLEncoder.encode(pairs[i],"UTF-8")).append('=').append(URLEncoder.encode(pairs[i+1],"UTF-8"));
        }
        return s.toString();
    }
    static boolean safePage(String page){
        try {
            URI uri=new URI(page);
            String host=uri.getHost();
            return "https".equals(uri.getScheme())&&host!=null&&(host.equals("feishu.cn")||host.endsWith(".feishu.cn"))
                   &&uri.getUserInfo()==null&&(uri.getPort()==-1||uri.getPort()==443);
        }catch(Exception ex){return false;}
    }
    static JSONObject https(String url,String body,String auth)throws Exception{
        boolean login=url.equals(REGISTER)||url.equals(AUTHORIZE)||url.equals(TOKEN);
        boolean read=url.equals(ME)||url.startsWith(HISTORY+"?")||url.startsWith(CHAT);
        if(!(login&&body!=null||read&&body==null))throw new IOException();
        if(auth!=null&&!(read&&auth.startsWith("Bearer ")||url.equals(AUTHORIZE)&&auth.startsWith("Basic ")))throw new IOException();
        HttpsURLConnection c=(HttpsURLConnection)new URL(url).openConnection();
        try{
            c.setConnectTimeout(6500);c.setReadTimeout(8500);c.setInstanceFollowRedirects(false);
            c.setUseCaches(false);c.setRequestProperty("Cache-Control","no-store");
            c.setRequestProperty("Accept","application/json");
            if(auth!=null)c.setRequestProperty("Authorization",auth);
            if(body!=null){
                c.setRequestMethod("POST");c.setDoOutput(true);
                c.setRequestProperty("Content-Type","application/x-www-form-urlencoded");
                byte[] b=Feed.bytes(body);c.setFixedLengthStreamingMode(b.length);
                try(OutputStream stream=c.getOutputStream()){stream.write(b);}
            }
            int code=c.getResponseCode();
            if(code==429)throw new Problem("飞书暂时限流或额度不足，本次已停止");
            if(code>=500||code>=300&&code<400)throw new IOException();
            InputStream input=code<300?c.getInputStream():c.getErrorStream();
            if(input==null)throw new IOException();
            JSONObject r=new JSONObject(Feed.read(input));
            if(code>=400&&!r.has("code")&&!r.has("error"))throw new IOException();
            return r;
        }finally{c.disconnect();}
    }
    void save()throws Exception{port.persist(state);}
    void clearPending(){
        for(String k:new String[]{"step","device_code","url","until","pace","poll","user_code"})state.remove(k);
    }
    void reset()throws Exception{
        state=new JSONObject();save();lastRequest=0;failed=false;status="已断开 · 仅保留自动提醒";
    }
    void removeSession(String statusText)throws Exception{
        clearPending();
        for(String k:new String[]{"access_token","refresh_token","valid_until","refresh_until","active","owner","cursor","validated","lastRead"})state.remove(k);
        status=statusText;save();
    }
    String begin(String chat)throws Exception{
        if(!chat.matches("oc_[A-Za-z0-9_-]{8,100}"))throw new Problem("请先用个人安装包配对");
        if(pending()&&state.optLong("until")>port.now()&&safePage(state.optString("url")))return state.getString("url");
        clearPending();
        boolean first=!state.has("client_id");
        JSONObject r;
        if(first)r=port.request(REGISTER,form("action","begin","archetype","PersonalAgent","auth_method","client_secret","request_user_info","open_id tenant_brand"),null);
        else {
            String client=state.getString("client_id");
            String auth=Base64.getEncoder().encodeToString(Feed.bytes(client+":"+state.getString("client_secret")));
            r=port.request(AUTHORIZE,form("client_id",client,"scope",SCOPES),"Basic "+auth);
        }
        if(!r.has("device_code")||r.optString("device_code").isEmpty())throw new Problem("飞书未提供授权入口，请稍后重试或检查组织权限");
        String code=r.optString("user_code");
        String page=first&&!code.isEmpty()?OPEN+"/page/cli?"+form("user_code",code):r.optString("verification_uri_complete");
        if(page.isEmpty())page=r.optString("verification_uri");
        if(!safePage(page))throw new Problem("无法核验飞书授权页，已停止跳转");
        long now=port.now();
        int period=Math.max(3,Math.min(30,r.optInt("interval",5)));
        state.put("step",first?"app":"user").put("url",page).put("user_code",code)
            .put("device_code",r.getString("device_code")).put("pace",period).put("poll",now+period)
            .put("until",now+Math.max(60,Math.min(1200,r.optInt("expire_in",r.optInt("expires_in",300)))));
        save();
        status=first?"第 1 步 · 请在飞书确认个人应用，然后返回":"第 2 步 · 请在飞书同意读取群消息，然后返回";
        return page;
    }
    void accept(JSONObject output,boolean refresh)throws Exception{
        if(output.optString("token_type","Bearer").equalsIgnoreCase("DPoP"))throw new Problem("该组织要求额外的应用认证，自动提醒仍可使用");
        if(output.optString("access_token").isEmpty())throw new Problem("飞书未返回访问许可，请重新授权");
        long t=port.now();
        state.put("access_token",output.getString("access_token")).put("valid_until",t+output.optLong("expires_in",7200));
        if(!output.optString("refresh_token").isEmpty()){
            state.put("refresh_token",output.getString("refresh_token"));
            long valid=output.optLong("refresh_token_expires_in",output.optLong("refresh_expires_in",0));
            if(valid>0)state.put("refresh_until",t+valid);
        }
        if(!refresh){
            state.put("active",true);state.remove("owner");state.remove("cursor");state.remove("validated");state.remove("lastRead");
        }
        clearPending();failed=false;save();
    }
    void advance()throws Exception{
        if(!pending())return;
        long now=port.now();
        if(now>=state.optLong("until")){
            clearPending();save();status="授权已过期，点按钮重新开始";return;
        }
        if(now<state.optLong("poll"))return;
        boolean app="app".equals(state.optString("step"));
        int pace=state.optInt("pace",5);state.put("poll",now+pace);
        JSONObject r=app?port.request(REGISTER,form("action","poll","device_code",state.getString("device_code")),null)
         :port.request(TOKEN,form("grant_type","urn:ietf:params:oauth:grant-type:device_code","device_code",state.getString("device_code"),
                            "client_id",state.getString("client_id"),"client_secret",state.getString("client_secret")),null);
        String err=r.optString("error");
        if("authorization_pending".equals(err))return;
        if("slow_down".equals(err)){int slower=Math.min(45,pace+5);state.put("pace",slower).put("poll",now+slower);return;}
        if(!err.isEmpty()||r.optInt("code",0)!=0){
            clearPending();save();
            status="飞书未完成授权，请重新确认。自动提醒仍可使用";return;
        }
        if(app){
            if(!r.optString("client_id").matches("cli_[A-Za-z0-9_-]+")||r.optString("client_secret").isEmpty())return;
            state.put("client_id",r.getString("client_id")).put("client_secret",r.getString("client_secret"));
            clearPending();save();
            status="第 1 步已完成 · 请点「授权读取群消息」";
        }else if(r.has("access_token")){
            accept(r,false);status="已授权 · 仅在提问时读群";
        }
    }
    void refresh()throws Exception{
        if(!state.has("refresh_token")||state.optLong("refresh_until",Long.MAX_VALUE)<=port.now()){
            removeSession("登录已过期，请重新授权问答");throw new Problem(status);
        }
        JSONObject r=port.request(TOKEN,form("grant_type","refresh_token","client_id",state.getString("client_id"),
                   "client_secret",state.getString("client_secret"),"refresh_token",state.getString("refresh_token")),null);
        if(!r.has("access_token")){
            if("invalid_grant".equals(r.optString("error"))||r.optInt("code")==20037||r.optInt("code")==20036){
                removeSession("登录已过期，请重新授权问答");throw new Problem(status);
            }
            throw new Problem("暂时无法续期飞书授权，稍后重试");
        }
        accept(r,true);
    }
    JSONObject data(String url)throws Exception{
        if(state.optLong("valid_until")<port.now()+120)refresh();
        JSONObject r=port.request(url,null,"Bearer "+state.getString("access_token"));
        int code=r.optInt("code",-1);
        if(code==0)return r.getJSONObject("data");
        if(code==99991663||code==99991668||code==99991677){
            state.put("valid_until",0);save();
            throw new Problem("授权已到期，下次提问时重新验证");
        }
        if(code==99991403)throw new Problem("飞书本月调用额度已用完，自动提醒继续工作");
        if(code==99991672||code==99991679)throw new Problem("飞书未授予读群权限，请重新授权");
        throw new Problem("飞书暂时无法读取原群，错误码 "+code);
    }
    boolean checkGroup(String id)throws Exception{
        if(!id.matches("oc_[A-Za-z0-9_-]{8,100}"))throw new Problem("未绑定原群，请重新配对");
        if(!state.has("owner")){
            String me=data(ME).optString("open_id");
            if(!me.matches("ou_[A-Za-z0-9_-]{8,100}"))throw new Problem("无法核实登录用户");
            state.put("owner",me);
        }
        JSONObject c=data(CHAT+id+"?user_id_type=open_id");
        boolean good="充电桩提醒".equals(c.optString("name"))&&"group".equals(c.optString("chat_mode"))
            &&"private".equals(c.optString("chat_type"))&&!c.optBoolean("external",true)&&"normal".equals(c.optString("chat_status"))
            &&state.getString("owner").equals(c.optString("owner_id"))&&c.optInt("user_count",-1)==1;
        state.put("validated",good).put("checked",port.now());save();
        if(!good)throw new Problem("原群或群成员变化，已暂停发送个人入口");
        return true;
    }
    // Only the explicit, time-limited OAuth flow can use this path.
    void authorizationStep(){
        if(!pending())return;
        try{advance();}
        catch(Exception ex){status=ex instanceof Problem?ex.getMessage():"暂时无法完成授权，请检查网络";}
    }
    // Called once per confirmed outgoing question, or a local "answer now" tap.
    // There is deliberately no scheduling, retry loop, token keepalive or baseline read.
    String askOnce(String chat,String proof,long sent){
        long t=port.now();
        if(!port.enabled())return "手机监测已暂停";
        if(!active()||pending())return "请先完成飞书问答授权";
        if(sent>t+2||t-sent>45||proof!=null&&!proof.matches("[a-f0-9]{64}"))return "本次触发已过期";
        if(lastRequest>0&&sent>=lastRequest-2&&sent-lastRequest<4)return "刚刚已检查，请勿重复点击";
        lastRequest=t;
        failed=false;
        try{
            checkGroup(chat);
            if(!port.enabled())return "手机监测已暂停";
            JSONObject result=data(HISTORY+"?"+form("container_id_type","chat","container_id",chat,"sort_type","ByCreateTimeDesc","page_size","3"));
            JSONArray list=result.getJSONArray("items");
            long old=state.optLong("cursor",0);
            PhoneInbox.Batch b=PhoneInbox.latest(list,port.stations(),chat,state.getString("owner"),old,port.now(),proof);
            state.put("lastRead",port.now()).put("checks",state.optLong("checks")+1);
            if(!b.reply()){
                save();
                status="没有匹配到新问题，可在通知栏手动检查一次";
            }else{
                if(!port.enabled())return "手机监测已暂停";
                // Save before Webhook delivery so a lost acknowledgement cannot duplicate it.
                state.put("cursor",b.high);save();
                if(!(b.command.isEmpty()?port.send(b.sites):port.command(b.command)))throw new Problem("未确认发送，请重新提问");
                status="已答复 · 待机不读群";
            }
        }catch(Exception e){
            failed=true;
            status=e instanceof Problem?e.getMessage():"本次问答未完成，请检查网络后再提问";
        }
        return status;
    }
    JSONObject view()throws Exception{
        return new JSONObject().put("active",active()).put("registered",state.has("client_id"))
          .put("pending",pending()).put("failed",failed).put("status",status).put("lastRead",state.optLong("lastRead"))
          .put("checks",state.optLong("checks"));
    }
}
