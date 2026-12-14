package cn.campus.bitpower;
import java.util.*;
import java.text.Normalizer;
import org.json.*;

/** Convert a single public campus map response to a compact catalog. No raw GID is retained. */
final class Campus {
    static String normalize(String raw){
        return Normalizer.normalize(raw,Normalizer.Form.NFKC).toLowerCase(Locale.ROOT)
          .replace("海淀区","").replace("北京理工大学","").replace("理工大学","").replace("北理工","")
          .replace("新一","新1").replace("十一","11").replace("一","1").replace("二","2").replace("三","3").replace("四","4")
          .replace("五教","5教").replace("学生","").replace("宿舍楼","公寓").replace("宿舍","公寓")
          .replace("车棚","").replace("教学楼","教").replace("公寓","").replace("号楼","").replace("号","")
          .replace("区","").replace("机","").replaceAll("[\\s·，,、。!！?？#-]+","");
    }
    private static final java.util.regex.Pattern ON_CAMPUS=java.util.regex.Pattern.compile("^(?:海淀区)?(?:(?:北京)?理工大学|理工(?=研究生))(?=.*(?:教学楼|食堂|学生公寓|学生宿舍|研究生|硕博公寓|[0-9]+号公寓|实验楼|实验室|主楼|求是楼|图书馆|体育馆|配电室|教学区|校内|学院|综合楼|科研楼|中心楼|体育场|创新楼|宿舍楼|校医院|新[0-9]+公寓|办公楼|大学生[0-9]+号公寓))(?!.*(?:家属|生活区|住宅|单元|教职工公寓|教工公寓|职工宿舍|职工公寓|物业|小区|校外|校门外|社区|居民|拆|烧|停用|脱机)).+");
    static boolean campus(String name){return ON_CAMPUS.matcher(name.trim()).matches();}
    static boolean extra(JSONObject site){return "nearby".equals(site.optString("source"));}
    static String shortName(String full){return full.replaceFirst("^(海淀区)?(北京)?理工大学","");}
    static JSONArray discover(JSONObject body,JSONArray sites)throws Exception{
        if(!"200".equals(body.optString("returnCode")))throw new java.io.IOException();
        Map<String,JSONObject> fixed=new HashMap<>();
        for(int i=0;i<sites.length();i++){
            JSONObject site=sites.getJSONObject(i);
            fixed.put(site.getString("hash"),site);
        }
        JSONArray rows=body.getJSONArray("deviceList"),out=new JSONArray();
        Set<String> seen=new HashSet<>(),duplicates=new HashSet<>();
        for(int i=0;i<rows.length();i++){
            JSONObject x=rows.optJSONObject(i);
            if(x!=null&&!seen.add(x.optString("GID")))duplicates.add(x.optString("GID"));
        }
        for(int i=0;i<rows.length()&&i<150;i++){
            JSONObject x=rows.optJSONObject(i);
            if(x==null||x.optInt("operatorId")!=100664||!(x.opt("GID") instanceof String))continue;
            String full=x.optString("deviceName").trim(),gid=x.optString("GID");
            if(!campus(full)||full.length()>72||full.matches("(?s).*[\\p{Cntrl}<>/:\\\\].*")||
               gid.isEmpty()||gid.length()>128||duplicates.contains(gid))continue;
            String h=Feed.hash(gid);
            JSONObject ref=fixed.get(h);
            if(ref!=null&&!full.equals(ref.optString("full")))continue;
            int total=Feed.num(x.optString("allChannel")),free=Feed.num(x.optString("freeChannel"));
            boolean offline="离线".equals(x.optString("deviceStatus"));
            if(!offline&&(!"在线".equals(x.optString("deviceStatus"))||total<1||total>100||free<0||free>total))continue;
            if(ref!=null&&ref.optInt("total")>0&&!offline&&ref.optInt("total")!=total)continue;
            String name=ref!=null?ref.getString("name"):shortName(full);
            if(name.isEmpty())continue;
            JSONObject item=new JSONObject().put("id",ref!=null?ref.getString("id"):"n"+h.substring(0,20))
                .put("code",h.substring(0,6)).put("name",name).put("hash",h).put("full",full)
                .put("source",ref!=null?ref.optString("source"):"nearby")
                .put("total",offline?(ref==null?0:ref.optInt("total")):total)
                .put("status",offline?"offline":"online").put("distance",Math.max(0,x.optInt("distance")));
            if(!offline)item.put("free",free);
            out.put(item);
        }
        if(out.length()==0)throw new java.io.IOException();
        return out;
    }
    static JSONObject metadata(JSONObject item)throws Exception{
        JSONObject copy=new JSONObject();
        for(String k:new String[]{"id","full","name","hash","source","total","code"})copy.put(k,item.get(k));
        return copy;
    }
    static boolean contains(JSONArray ids,String id){
        for(int i=0;i<ids.length();i++)if(id.equals(ids.optString(i)))return true;
        return false;
    }
    static JSONObject byId(JSONArray stations,String id){
        for(int i=0;i<stations.length();i++){
            JSONObject s=stations.optJSONObject(i);
            if(s!=null&&id.equals(s.optString("id")))return s;
        }
        return null;
    }
    static JSONArray match(JSONArray catalog,String q)throws Exception{
        JSONArray out=new JSONArray();
        String key=normalize(q);
        for(int i=0;i<catalog.length();i++){
            JSONObject s=catalog.getJSONObject(i);
            if(key.isEmpty()||normalize(s.getString("full")).contains(key)||normalize(s.getString("name")).contains(key)
                 ||key.equals(s.optString("code")))out.put(s);
        }
        return out;
    }
    static String command(String text){
        if(text==null||text.length()>70)return "";
        String t=Normalizer.normalize(text,Normalizer.Form.NFKC).trim().replaceFirst("^@(?:北理充电助手|_user_[0-9]+)\\s*","");
        if(t.matches(".*[\\p{Cntrl}<>/{}:\\\\].*")||t.matches(".*(?:支付|密码|删除|关闭|停用|取消|密钥|授权|绑定|机器人|群聊|配置|设置).*"))return "";
        if(t.matches("^(?:附近|找桩|搜索充电桩|添加|加入监测|添加监测)\\s*[一-鿿A-Za-z0-9·#（()）\\s?!-]{0,48}$"))
            return t.replaceFirst("^添加监测|^加入监测","添加").replaceFirst("^找桩|^搜索充电桩","附近");
        return "";
    }
    static String describe(JSONArray matches,JSONArray ids,boolean adding)throws Exception{
        int n=matches.length();
        StringBuilder sb=new StringBuilder(Feed.PREFIX+" · 附近设备\n");
        if(n==0)return sb.append("校内列表没有匹配的设备。可在北理充电「找桩」刷新后再试。").toString();
        sb.append("找到 ").append(n).append(" 台");
        if(adding&&n>1)sb.append("，请指定一台，尚未添加");
        for(int i=0;i<n&&i<16;i++){
            JSONObject s=matches.getJSONObject(i);
            sb.append('\n').append(s.getString("name")).append(" · ");
            if("offline".equals(s.optString("status")))sb.append("离线");
            else sb.append(s.getInt("free")).append('/').append(s.getInt("total")).append(" 空闲");
            sb.append(contains(ids,s.optString("id"))?" · 已关注":" · #"+s.getString("code"));
        }
        if(n>16)sb.append("\n先显示前 16 台，可加楼名缩小范围。");
        return sb.append("\n发送「添加 #编号」可加入监测，也可在软件的「找桩」里操作。").toString();
    }
}
