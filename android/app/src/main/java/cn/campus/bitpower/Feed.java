package cn.campus.bitpower;
import org.json.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.io.*;
import javax.net.ssl.HttpsURLConnection;
import java.net.URL;
import java.security.*;
import javax.crypto.*;
import javax.crypto.spec.*;

final class Feed {
    static final String NEAR="https://wx.99cda.com/cda-wx/getNearDevice.do";
    static final String QUERY="latitudeAndLongitude=116.322%2C39.958&offSet=0&pageSize=40&distance=1000";
    static final String AREA="latitudeAndLongitude=116.322%2C39.958&offSet=0&pageSize=150&distance=2000";
    static final String HOOK="https://open\\.feishu\\.cn/open-apis/bot/v2/hook/[A-Za-z0-9_-]{16,120}";
    static final TimeZone BJ=TimeZone.getTimeZone("GMT+08:00");
    static final String PREFIX="北理充电助手";
    static byte[] bytes(String s){return s.getBytes(StandardCharsets.UTF_8);}
    static String read(InputStream stream)throws Exception{
        ByteArrayOutputStream out=new ByteArrayOutputStream();
        try(InputStream in=stream){
            byte[] b=new byte[8192]; int n;
            while((n=in.read(b))!=-1){
                if(out.size()+n>524288)throw new IOException();
                out.write(b,0,n);
            }
        }
        return out.toString("UTF-8");
    }
    static JSONObject request(String url, String data, boolean isNear)throws Exception {
        if(isNear?!NEAR.equals(url):!url.matches(HOOK)) throw new IOException();
        HttpsURLConnection c=(HttpsURLConnection)new URL(url).openConnection();
        try {
            c.setConnectTimeout(9000); c.setReadTimeout(10000);
            c.setInstanceFollowRedirects(false); c.setUseCaches(false);
            c.setRequestMethod("POST");
            c.setRequestProperty("Accept","*/*");
            c.setRequestProperty("Cache-Control","no-cache");
            if(isNear)c.setRequestProperty("Referer","https://wx.99cda.com/cda-wx/siteList.html");
            c.setRequestProperty("Content-Type",(isNear?"application/x-www-form-urlencoded":"application/json")+"; charset=UTF-8");
            c.setDoOutput(true);
            byte[] body=bytes(data);c.setFixedLengthStreamingMode(body.length);
            try(OutputStream out=c.getOutputStream()){out.write(body);}
            if(c.getResponseCode()!=200)throw new IOException();
            return new JSONObject(read(c.getInputStream()));
        } finally {c.disconnect();}
    }
    static String hash(String id)throws Exception {
        byte[] digest=MessageDigest.getInstance("SHA-256").digest(bytes(id));
        StringBuilder sb=new StringBuilder();
        for(byte b:digest)sb.append("0123456789abcdef".charAt((b&255)>>4)).append("0123456789abcdef".charAt(b&15));
        return sb.toString();
    }
    static int num(String n){return n.matches("[0-9]{1,3}")?Integer.parseInt(n):-1;}
    static JSONObject parse(JSONObject body, JSONArray sites)throws Exception{
        if(!"200".equals(body.optString("returnCode")))throw new IOException();
        JSONArray list=body.getJSONArray("deviceList");
        Map<String,JSONObject> byId=new HashMap<>(); Set<String> duplicate=new HashSet<>();
        for(int i=0;i<list.length();i++){
            JSONObject item=list.optJSONObject(i);
            if(item==null||!(item.opt("GID") instanceof String))continue;
            String k=hash(item.optString("GID"));
            if(byId.put(k,item)!=null)duplicate.add(k);
        }
        JSONObject rows=new JSONObject();int ok=0;
        for(int i=0;i<sites.length();i++){
            JSONObject s=sites.getJSONObject(i);
            String h=s.getString("hash");
            JSONObject item=byId.get(h), r=new JSONObject();
            String status="mini".equals(s.optString("source"))?"mini":"missing";
            if(item!=null){
                int free=num(item.optString("freeChannel")),total=num(item.optString("allChannel"));
                if(duplicate.contains(h)||!s.getString("full").equals(item.optString("deviceName").trim()))status="invalid";
                else if("离线".equals(item.optString("deviceStatus"))){status="offline";ok++;}
                else if("在线".equals(item.optString("deviceStatus"))&&total>0&&(total==s.optInt("total",10)||Campus.extra(s)&&s.optInt("total")==0&&total<=100)&&free>=0&&free<=total){
                    status="online";ok++;
                    r.put("free",free);r.put("total",total);
                }else status="invalid";
            }
            r.put("status",status);rows.put(s.getString("id"),r);
        }
        if(ok==0)throw new IOException();
        return rows;
    }
    static JSONObject fetch(JSONArray sites)throws Exception{
        String form=QUERY;
        for(int i=0;i<sites.length();i++)if(Campus.extra(sites.getJSONObject(i))){form=AREA;break;}
        return parse(request(NEAR,form,true),sites);
    }
    static String clock(long now){
        Calendar t=Calendar.getInstance(BJ);t.setTimeInMillis(now*1000L);
        return String.format(Locale.US,"%02d:%02d",t.get(Calendar.HOUR_OF_DAY),t.get(Calendar.MINUTE));
    }
    static boolean quiet(JSONObject cfg,long now){
        String a=cfg.optString("from"),b=cfg.optString("to"),clock=clock(now);
        if(a.equals(b))return false;
        boolean after=clock.compareTo(a)>=0, before=clock.compareTo(b)<0;
        return a.compareTo(b)<0 ? after&&before : after||before;
    }
    static String cycle(JSONObject cfg,long now){
        if(cfg.optString("from").equals(cfg.optString("to")))return "always";
        if(clock(now).compareTo(cfg.optString("to"))<0)now-=86400;
        return String.valueOf((now+28800)/86400);
    }
    // Only verified counts from the device list participate in notifications.
    static boolean counted(JSONObject row){
        if(row==null||!"online".equals(row.optString("status"))||row.has("ports")||"wechat".equals(row.optString("source")))return false;
        int free=num(row.optString("free")),total=num(row.optString("total"));
        return total>0&&free>=0&&free<=total;
    }
    static List<String> transitions(JSONObject cfg,JSONObject prev,JSONObject rows,long now)throws Exception{
        List<String> keys=new ArrayList<>();
        if(quiet(cfg,now))return keys;
        JSONArray ids=cfg.getJSONArray("ids");
        String day=cycle(cfg,now);
        if(!day.equals(prev.optString("_day"))){
            while(prev.length()>0)prev.remove(prev.keys().next());
            prev.put("_day",day);
        }
        for(int k=0;k<ids.length();k++){
            String key=ids.getString(k); JSONObject r=rows.optJSONObject(key);
            if(!counted(r))continue;
            if(r.getInt("free")==0)prev.put(key,0);
            else if(prev.optInt(key,0)==0)keys.add(key);
        }
        return keys;
    }
    static String message(JSONObject cfg,JSONObject rows,JSONArray sites,long now,List<String> hits,boolean test)throws Exception{
        Set<String> ids=new HashSet<>();
        JSONArray arr=cfg.getJSONArray("ids");
        for(int i=0;i<arr.length();i++)ids.add(arr.getString(i));
        int count=0,free=0,n=0;StringBuilder changes=new StringBuilder(),more=new StringBuilder();
        for(int i=0;i<sites.length();i++){
            JSONObject s=sites.getJSONObject(i);String id=s.getString("id");
            if(!ids.contains(id))continue;
            JSONObject r=rows.optJSONObject(id);
            if(!counted(r))continue;
            count++;int f=r.getInt("free");if(f<=0)continue;
            n++;free+=f;boolean news=!test&&hits.contains(id);
            StringBuilder b=(news?changes:more).append('\n').append(s.getString("name")).append("  ");
            b.append(f).append('/').append(r.optInt("total")).append(" 个空位");
        }
        return PREFIX+" · "+(test?"连接测试":"有空位")+"\n"+clock(now)+"  已核实 "+count+"/"+ids.size()+" 台\n"+
            (count>0?n+" 台有空位，共 "+free+" 个插座":"当前没有已核实的空闲数据")+changes+more+
            (count<ids.size()?"\n未核实设备不计入总数":"")+"\n空闲数来自车充安，出发前请在小程序复核。";
    }
    static JSONObject payload(String text,String secret,long epoch)throws Exception{
        JSONObject p=new JSONObject().put("msg_type","text").put("content",new JSONObject().put("text",text));
        if(!secret.isEmpty()){
            Mac mac=Mac.getInstance("HmacSHA256");mac.init(new SecretKeySpec(bytes(epoch+"\n"+secret),"HmacSHA256"));
            p.put("timestamp",Long.toString(epoch)).put("sign",Base64.getEncoder().encodeToString(mac.doFinal()));
        }
        return p;
    }
    static void post(JSONObject bot,String message,Map<String,String> buttons)throws Exception{
        submit(bot,compose(bot,message,buttons));
    }
    static String deskKey(JSONObject bot,String id)throws Exception{
        JSONObject desk=bot.optJSONObject("desk");
        if(desk==null||desk.length()==0||!bot.has("link"))return "";
        if(desk.has(id))return desk.getString(id);
        if(!id.matches("n[0-9a-f]{20}")||!bot.has("hook"))return "";
        Mac mac=Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(bytes(bot.getString("hook")),"HmacSHA256"));
        byte[] v=mac.doFinal(bytes("bitpower/desktop/v1:"+id));
        StringBuilder token=new StringBuilder();
        for(int i=0;i<14;i++)token.append(String.format(Locale.US,"%02x",v[i]&255));
        return token.toString();
    }
    static JSONObject compose(JSONObject bot,String message,Map<String,String> buttons)throws Exception{
        JSONObject p=payload(message,bot.optString("secret"),System.currentTimeMillis()/1000);
        String link=bot.optString("link");
        if(link.matches(Jump.LIST)){
            String[] lines=message.split("\n"); JSONArray content=new JSONArray();
            for(int i=1;i<lines.length;i++){
                String line=lines[i];JSONArray row=new JSONArray();
                for(Map.Entry<String,String> e:buttons.entrySet()){
                    String name=e.getKey();
                    if((line.equals(name)||line.startsWith(name+" "))&&e.getValue().matches(Jump.WX)){
                        int n=line.indexOf(name)+name.length();
                        row.put(new JSONObject().put("tag","a").put("href",e.getValue()).put("text",line.substring(0,n)));
                        line=line.substring(n);break;
                    }
                }
                row.put(new JSONObject().put("tag","text").put("text",line));
                for(Map.Entry<String,String> e:buttons.entrySet()){
                    if(!e.getKey().startsWith("@pc:"))continue;
                    String name=e.getKey().substring(4);
                    if((lines[i].equals(name)||lines[i].startsWith(name+" "))&&e.getValue().matches("station[.][a-z0-9]+[.][a-f0-9]{28}")){
                        row.put(new JSONObject().put("tag","a").put("text","   电脑查看").put("href","http://127.0.0.1:18729/s/"+e.getValue().split("[.]")[1]+"/"+e.getValue().split("[.]")[2]));
                    }
                }
                content.put(row);
            }
            content.put(new JSONArray().put(new JSONObject().put("tag","a").put("href",link).put("text","打开车充安 · 常用设备")));
            content.put(new JSONArray().put(new JSONObject().put("tag","text").put("text","手机点设备名进微信。电脑查看仅在本机程序运行时可用。")));
            JSONObject post=new JSONObject().put("zh_cn",new JSONObject().put("title",lines[0]).put("content",content));
            p.put("msg_type","post").put("content",new JSONObject().put("post",post));
        }
        return p;
    }
    static void submit(JSONObject bot,JSONObject p)throws Exception{
        JSONObject r=request(bot.getString("hook"),p.toString(),false);
        String code=r.optString("code",r.optString("StatusCode",""));
        if(!"0".equals(code))throw new IOException("Feishu "+(code.matches("[0-9]+")?code:"?"));
    }
}
