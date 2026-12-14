package cn.campus.bitpower;

import java.util.*;
import java.util.regex.*;
import java.text.Normalizer;
import org.json.*;

/** Local, deterministic rules. No message text or sender data is logged. */
final class PhoneInbox {
    static final long MAX_AGE=180;
    static class Batch {
        long high;
        final JSONArray sites=new JSONArray();
        String command="";
        boolean reply(){return sites.length()>0||!command.isEmpty();}
    }
    static boolean matches(String s,String pattern){return Pattern.compile(pattern).matcher(s).find();}
    static String normalized(String text){
        if(text==null||text.length()>200)return "";
        String s=Normalizer.normalize(text,Normalizer.Form.NFKC).trim().toLowerCase(Locale.ROOT);
        s=s.replaceFirst("^@(?:北理充电助手|_user_[0-9]+)\\s*","").replaceAll("\\s+","").replaceAll("[?!。~]+$","");
        if(matches(s,"[/\\\\{}]|://|付款|支付|退款|暂停|停止|删除|重置|密码|密钥|配对|配置|关闭|打开设置|webhook|open_id"))return "";
        return s.replace("十一","11").replace('一','1').replace('二','2').replace('三','3').replace('四','4').replace('五','5');
    }
    static Set<String> scope(String input,JSONArray stations)throws Exception{
        LinkedHashSet<String> target=new LinkedHashSet<>();
        String s=normalized(input);
        if(s.isEmpty()||s.matches("[0-9]+")||matches(s,"家属区|生活区|校外|教职工公寓"))return target;
        if(!Campus.command(input).isEmpty())return target;
        String focus=Campus.normalize(s.replaceFirst("^(?:现在|查1下|查一下|查询|查|看看|请问|帮我查)","").replaceFirst("(?:(?:的)?(?:具体)?(?:查编号|空的是几号|空的|哪(?:一|1|几|个|些)(?:个)?(?:口|通道|路|插座)|哪个空|几号(?:空|通道|可以|能用|可用)|有哪几个|有哪几路|可用编号|空号)|现在|还有|有没有|有空|有位|有没|有可用|充电桩|可用|能充|空位|空闲|怎么样|如何|满了|呢|吗).*$",""));
        if(focus.length()>=2)for(int i=0;i<stations.length();i++){
            JSONObject site=stations.getJSONObject(i);
            if(Campus.extra(site)&&(matches(Campus.normalize(site.optString("name")),Pattern.quote(focus)+(Character.isDigit(focus.charAt(focus.length()-1))?"(?![0-9])":""))||focus.equals(site.optString("code"))))target.add(site.getString("id"));
        }
        if(!target.isEmpty()||matches(s,"硕博|新1|求是楼|主楼"))return target;
        final String place="5号?教(?:学楼)?|教学楼5号|(?:学生)?(?:公寓|宿舍)?11号?(?:楼|公寓|宿舍)?|学生公寓|公寓|宿舍|(?:教工)?食堂|信息科学实验楼(?:南侧)?|实验楼|信息楼|信息科学|信科|研究生(?:教学楼)?(?:北侧)?|研教|研楼";
        boolean shortName=matches(s,"^(?:查|查询|看看)?(?:"+place+")(?:[·-]?[1-9]号?机?)?(?:呢|如何|怎么样|还有吗|有吗|有空吗|满了吗)?$");
        boolean words=matches(s,"空的是几号|哪几路|哪一路|哪个口|哪几个口|几号空|哪个空|几号能用|几号可以用|空号|查编号|空位|空闲|空的|空着|有位|满位|满了吗|满了没|可用|能充|可以充|哪里充|哪儿充|充电桩|电桩|充电位|充电情况|充电状态|通道|插座|有桩吗|有桩没|有位置吗|还有位置|哪里有桩");
        if(!shortName&&!words&&!matches(s,"^(?:查|查下|查一下|查询|状态|充电|有空吗|[1-4]号机|现在有哪些充电桩空闲)$"))return target;
        if(matches(s,"(?:[05-9]|[1-9][0-9]+)号机|(?<![0-9])(?!5号?教)[0-9]+号?教学楼|(?<![0-9])(?!11号)[0-9]+号楼|(?<![0-9])(?!11号?公寓)[0-9]+号?公寓"))return target;
        Matcher building=Pattern.compile(place).matcher(s);
        while(building.find()){
            String token=building.group();
            if(token.contains("食堂")){target.add("canteen");continue;}
            if(matches(token,"实验楼|信息|信科")){target.add("lab");continue;}
            if(matches(token,"研究生|研教|研楼")){target.add("grad");continue;}
            boolean dorm=matches(token,"11|公寓|宿舍");
            String key=dorm?"dorm":"class";
            int count=dorm?2:4;
            String suffix=s.substring(building.end()).split("和|以及|还有哪|、|,|与",2)[0];
            Matcher machine=Pattern.compile("^(?:的|[·-])?([0-9]{1,2})号?(?=机|$|呢|还|有|空|怎|满|可|能)").matcher(suffix);
            if(machine.find()){
                int id=Integer.parseInt(machine.group(1));
                if(id<1||id>count)return new LinkedHashSet<>();
                target.add(key+id);
            }else for(int k=1;k<=count;k++)target.add(key+k);
        }
        if(target.isEmpty()){
            Matcher ind=Pattern.compile("([1-4])号机").matcher(s);
            if(ind.find()){target.add("class"+ind.group(1));if(Integer.parseInt(ind.group(1))<=2)target.add("dorm"+ind.group(1));}
            else if(!matches(s,"[0-9]+号(?:机|楼)|[0-9]+号?教学楼")){
                for(int i=0;i<stations.length();i++)target.add(stations.getJSONObject(i).getString("id"));
            }
        }
        return target;
    }
    static long position(JSONObject msg){
        if(msg==null)return -1;
        return msg.optLong("message_position",-1);
    }
    static String fingerprint(String text)throws Exception{
        String s=normalized(text);
        return s.isEmpty()?"":Feed.hash(s);
    }
    // Only the newest user text in the already verified group may be answered.
    // An automated wakeup must match the newly displayed outgoing bubble as well.
    static Batch latest(JSONArray messages,JSONArray stations,String chat,String me,long cursor,long now,String proof)throws Exception{
        Batch out=new Batch();out.high=cursor;
        if(chat.isEmpty()||me.isEmpty())return out;
        JSONObject candidate=null;
        for(int i=0;i<messages.length();i++){
            JSONObject m=messages.optJSONObject(i);
            if(m==null||!chat.equals(m.optString("chat_id")))continue;
            long pos=position(m);
            if(pos<0)continue;
            out.high=Math.max(out.high,pos);
            if(pos<=cursor||!"text".equals(m.optString("msg_type"))||m.optBoolean("deleted")||m.optBoolean("updated"))continue;
            JSONObject author=m.optJSONObject("sender");
            if(author==null||!"user".equals(author.optString("sender_type"))||!me.equals(author.optString("id"))||author.optBoolean("is_agent"))continue;
            long age=now-m.optLong("create_time",0)/1000;
            if(age>(proof==null?MAX_AGE:60)||age< -30)continue;
            if(pos>position(candidate))candidate=m;
        }
        if(candidate==null)return out;
        String q;
        try{q=new JSONObject(candidate.getJSONObject("body").getString("content")).getString("text");}
        catch(Exception invalid){return out;}
        if(proof!=null&&!proof.equals(fingerprint(q)))return out;
        out.command=Campus.command(q);
        if(!out.command.isEmpty())return out;
        Set<String> keys=scope(q,stations);
        for(int i=0;i<stations.length();i++){
            JSONObject s=stations.getJSONObject(i);
            if(keys.contains(s.getString("id")))out.sites.put(s);
        }
        return out;
    }
    static String answer(JSONArray sites,JSONObject rows,long now)throws Exception{
        int checked=0,total=0,missing=0;StringBuilder lines=new StringBuilder();
        for(int i=0;i<sites.length();i++){
            JSONObject site=sites.getJSONObject(i),r=rows.optJSONObject(site.getString("id"));
            String status=r==null?"":r.optString("status");
            if("online".equals(status)&&!Feed.counted(r))status="invalid";
            lines.append('\n').append(site.getString("name")).append("  ");
            if("online".equals(status)){
                int free=r.getInt("free");checked++;total+=free;
                lines.append(free==0?"满位":free+"/"+r.getInt("total")+" 个空位");
            }else if("offline".equals(status))lines.append("离线");
            else {missing++;lines.append("mini".equals(site.optString("source"))?"待核实，请进微信查看":"待核实");}
        }
        return Feed.PREFIX+" · "+(total>0?"有 "+total+" 个空位":checked>0?"已查设备暂无空位":"暂未核实空位")+
           "\n"+Feed.clock(now)+"  已核实 "+checked+"/"+sites.length()+" 台"+lines+(missing>0?"\n待核实设备未计入空闲总数。":"");
    }
}
