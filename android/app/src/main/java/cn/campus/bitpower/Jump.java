package cn.campus.bitpower;

import java.net.*;
import javax.net.ssl.HttpsURLConnection;
import java.io.*;
import java.util.*;
import java.util.regex.*;
import org.json.*;

/** Uses only the operator's published device list and its fallback launch action. */
final class Jump {
    static final String BASE="https://wx.99cda.com/cda-wx/";
    static final String START="pages/startCharging/startCharging";
    static final String LIST="https?://wx\\.99cda\\.com/cda-wx/deviceStorePage\\.do\\?openId=[A-Za-z0-9_-]{12,80}";
    static final String WX="weixin://dl/business/\\?t=[A-Za-z0-9_-]{5,160}";
    private String cookie="";
    private JSONArray devices;
    private JSONObject area;
    static String campusId(JSONObject area,JSONObject site)throws Exception{
        JSONObject match=Campus.byId(Campus.discover(area,new JSONArray().put(site)),site.getString("id"));
        if(match==null||!site.getString("full").equals(match.getString("full"))||
           !site.getString("hash").equals(match.getString("hash")))throw new IOException();
        JSONArray source=area.getJSONArray("deviceList");
        for(int i=0;i<source.length();i++){
            JSONObject row=source.optJSONObject(i);
            if(row!=null&&site.getString("hash").equals(Feed.hash(row.optString("GID"))))return row.getString("GID");
        }
        throw new IOException();
    }
    private String read(String path,String data)throws Exception{
        HttpsURLConnection c=(HttpsURLConnection)new URL(BASE+path).openConnection();
        try{
            c.setConnectTimeout(5800);c.setReadTimeout(5800);c.setUseCaches(false);
            c.setInstanceFollowRedirects(false);
            if(!cookie.isEmpty())c.setRequestProperty("Cookie",cookie);
            c.setRequestProperty("Accept","*/*");
            if(data!=null){
                c.setRequestMethod("POST");c.setDoOutput(true);
                c.setRequestProperty("Content-Type","application/x-www-form-urlencoded; charset=UTF-8");
                c.setRequestProperty("X-Requested-With","XMLHttpRequest");
                byte[] b=Feed.bytes(data);c.setFixedLengthStreamingMode(b.length);
                try(OutputStream os=c.getOutputStream()){os.write(b);}
            }
            if(c.getResponseCode()!=200)throw new IOException();
            for(Map.Entry<String,List<String>> h:c.getHeaderFields().entrySet()){
                if(!"set-cookie".equalsIgnoreCase(h.getKey()))continue;
                for(String value:h.getValue())if(value.startsWith("SESSION="))cookie=value.split(";")[0];
            }
            return Feed.read(c.getInputStream());
        }finally{c.disconnect();}
    }
    static String prop(String html,String prop)throws IOException{
        Matcher m=Pattern.compile("\\b"+prop+"\\s*[:=]\\s*['\"]([^'\"\\r\\n]+)['\"]").matcher(html);
        if(!m.find())throw new IOException();
        return m.group(1);
    }
    static String enc(String v)throws Exception{return URLEncoder.encode(v,"UTF-8");}
    String resolve(String link,JSONObject site)throws Exception{
        if(!link.matches(LIST))throw new IOException();
        if(devices==null){
            read(link.substring(link.indexOf("deviceStorePage.do")),null);
            devices=new JSONArray(read("lastDeviceList.do",null));
        }
        String id=null;
        for(int i=0;i<devices.length();i++){
            JSONObject d=devices.getJSONObject(i);
            if(site.getString("full").equals(d.optString("device_name"))&&Feed.hash(d.optString("gid")).equals(site.getString("hash"))){
                id=d.getString("gid");break;
            }
        }
        if(Campus.extra(site)||id==null&&"near".equals(site.optString("source"))){
            if(area==null)area=new JSONObject(read("getNearDevice.do",Feed.AREA));
            id=campusId(area,site);
        }
        if(id==null)throw new IOException();
        String html=read("chargingBike.do?GID="+enc(id),null);
        String path=prop(html,"path").split("[?]")[0],q=prop(html,"query"),env=prop(html,"envVersion");
        if(!START.equals(path)||!q.contains("GID="+id)||!q.contains("wechatNo="+link.split("openId=")[1])||
           !html.contains("generateScheme.do")||!env.matches("trial|release"))throw new IOException();
        JSONObject res=new JSONObject(read("generateScheme.do","path="+enc(path)+"&query="+enc(q)+"&envVersion=release"));
        String url=res.optString("data");
        if(!"0".equals(res.optString("code"))||!url.matches(WX))throw new IOException();
        return url;
    }
}
