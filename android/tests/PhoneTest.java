package cn.campus.bitpower;
import java.io.*;
import java.util.*;
import org.json.*;

/** Offline transport spy with realistic Feishu response shapes and Beijing times. */
public final class PhoneTest implements MobileFeishu.Port {
    long now=1797090780L;
    int sends,reads,refreshes,saves,calls,groups;
    boolean working=true,solo=true,allow=true;
    JSONObject store;
    JSONArray stations,inbox=new JSONArray();
    static int checks;
    static void expect(boolean ok,String msg){checks++;if(!ok)throw new AssertionError(msg);}
    static String group="oc_testprivate123456",owner="ou_testowner123456";
    public long now(){return now;}
    public JSONArray stations(){return stations;}
    public boolean enabled(){return working;}
    public void persist(JSONObject s)throws Exception{store=new JSONObject(s.toString());saves++;}
    public boolean command(String q){sends++;return allow;}
    public boolean send(JSONArray rows)throws Exception{sends++;return allow;}
    public JSONObject request(String url,String body,String auth)throws Exception{
        calls++;
        if(url.equals(MobileFeishu.REGISTER)){
            if(body.contains("action=begin"))return new JSONObject().put("device_code","fake1").put("user_code","fake_usercode").put("interval",5);
            return new JSONObject().put("client_id","cli_xx123").put("client_secret","fake_secret");
        }
        if(url.equals(MobileFeishu.AUTHORIZE)){
            expect(auth.startsWith("Basic ")&&body.contains("get_as_user")&&body.contains("offline_access")&&!body.contains("send_as_user"),"read-only authorisation");
            return new JSONObject().put("device_code","fake2").put("verification_uri_complete","https://accounts.feishu.cn/test");
        }
        if(url.equals(MobileFeishu.TOKEN)){
            if(body.contains("grant_type=refresh_token"))refreshes++;
            return new JSONObject().put("access_token","temporary"+refreshes).put("refresh_token","renew"+refreshes).put("expires_in",3600);
        }
        expect(auth.equals("Bearer temporary"+refreshes),"auth header");
        JSONObject data=new JSONObject();
        if(url.equals(MobileFeishu.ME))data.put("open_id",owner);
        else if(url.equals(MobileFeishu.CHAT+group+"?user_id_type=open_id")){groups++;data.put("name","充电桩提醒").put("external",false).put("chat_type","private").put("chat_mode","group")
            .put("chat_status","normal").put("owner_id",owner).put("user_count",solo?"1":"2");}
        else if(url.startsWith(MobileFeishu.HISTORY+"?")&&url.contains("container_id="+group+"&")){
            expect(url.contains("page_size=3"),"bounded history");reads++;data.put("items",inbox);
        }else throw new AssertionError("unexpected endpoint");
        return new JSONObject().put("code",0).put("data",data);
    }
    JSONObject msg(int pos,String q)throws Exception{
        return new JSONObject().put("chat_id",group).put("msg_type","text").put("message_position",String.valueOf(pos)).put("create_time",Long.toString(now*1000))
         .put("sender",new JSONObject().put("id",owner).put("sender_type","user").put("is_agent",false))
         .put("body",new JSONObject().put("content",new JSONObject().put("text",q).toString()));
    }
    void countCases()throws Exception{
        JSONObject cfg=new JSONObject().put("ids",new JSONArray().put("class1").put("grad"));
        JSONObject counted=new JSONObject().put("status","online").put("free",10).put("total",10);
        JSONObject rows=new JSONObject().put("class1",counted).put("grad",new JSONObject().put("status","mini"));
        String push=Feed.message(cfg,rows,stations,now,Arrays.asList("class1"),false);
        String response=PhoneInbox.answer(stations,rows,now);
        expect(push.contains("10/10 个空位")&&!push.contains("号全部可用"),"notification shows totals only");
        expect(response.contains("有 10 个空位")&&response.contains("微信")&&!response.contains("查编号")&&!response.contains("号全部可用"),"unknown devices can open WeChat without a lookup prompt");
        counted.put("free",2);
        response=PhoneInbox.answer(stations,rows,now);
        expect(response.contains("2/10 个空位")&&!response.contains("查号")&&!response.contains("查编号"),"partial count stays visible");
        rows.put("grad",new JSONObject().put("status","online").put("source","wechat").put("siteId","grad")
            .put("free",1).put("total",10).put("at",now).put("ports",new JSONArray().put(7)));
        response=PhoneInbox.answer(stations,rows,now);
        expect(response.contains("有 2 个空位")&&!response.contains("7 号可用"),"ignore old page readings");
    }
    void screenCases()throws Exception{
        expect(!QuestionGate.question("11号楼现在还有几个空位？",stations).isEmpty(),"natural question");
        QuestionGate g=new QuestionGate();
        String old=QuestionGate.question("五教",stations)+"/1",newQ=QuestionGate.question("11号楼有空闲充电桩吗",stations);
        expect(QuestionGate.title("充电桩提醒 (1)")&&!QuestionGate.title("充电桩提醒（2）")&&!QuestionGate.title("转发 充电桩提醒"),"exact group header");
        expect(QuestionGate.question("北理充电助手 · 有 2 个空位",stations).isEmpty()&&QuestionGate.question("充电桩提醒",stations).isEmpty(),"no bot reply or title");
        expect(g.observe(1,10,false,false,old)==null,"opening history");
        expect(g.observe(1,100,true,false,old)==null,"typing");
        expect(g.observe(1,200,false,false,old)==null,"erased draft");
        expect(g.observe(1,5000,false,false,newQ+"/1")==null,"scroll later");
        g.observe(1,6000,true,false,old);
        expect(g.observe(1,6100,false,true,newQ+"/1").equals(newQ),"send");
        expect(g.observe(1,6200,false,false,newQ+"/1")==null,"single signal");
        g.observe(1,8000,true,false,old);
        expect(g.observe(2,8200,false,false,newQ+"/1")==null,"window change");
        g.observe(2,8500,true,false,newQ+"/1");
        expect(newQ.equals(g.observe(2,9000,false,false,newQ+"/2")),"repeat question as new bubble");
    }
    void catalogCases()throws Exception{
        JSONArray list=new JSONArray();
        for(int i=0;i<4;i++){
            list.put(new JSONObject().put("operatorId",100664).put("deviceName",i==0?"理工大学新1学生公寓":i==3?"其他小区":"北京理工大学硕博公寓A区车棚"+i+"号机")
                .put("GID","sample"+i).put("deviceStatus",i==0?"离线":"在线").put("allChannel",10).put("freeChannel",i));
        }
        JSONObject body=new JSONObject().put("returnCode","200").put("deviceList",list);
        JSONArray area=Campus.discover(body,stations);
        expect(area.length()==3&&Campus.match(area,"新一宿舍楼").length()==1,"campus search");
        expect(Campus.match(area,"硕博公寓").length()==2&&Campus.match(area,"硕博A1").length()==1,"precise vs ambiguous");
        expect(!area.toString().contains("sample"),"no raw GID");
        expect(Campus.match(area,"#"+area.getJSONObject(2).getString("code")).length()==1,"code");
        expect(Campus.command("添加 新1宿舍楼").startsWith("添加")&&Campus.command("附近 硕博公寓").startsWith("附近"),"command");
        expect(Campus.command("添加 https://bad").isEmpty()&&Campus.command("删除所有监测").isEmpty(),"reject unsafe");
        expect(!QuestionGate.question("添加 硕博公寓A区1号机",stations).isEmpty(),"send signal");
        expect(PhoneInbox.latest(new JSONArray().put(msg(80,"添加 新1")),stations,group,owner,79,now,PhoneInbox.fingerprint("添加 新1")).command.equals("添加 新1"),"authenticated add");
        expect(PhoneInbox.latest(new JSONArray().put(msg(80,"添加 新1")),stations,group,owner,80,now,null).command.isEmpty(),"no replay");
        JSONObject off=Campus.metadata(area.getJSONObject(0));
        expect(off.getInt("total")==0,"offline unknown capacity");
        list.getJSONObject(0).put("deviceStatus","在线").put("freeChannel",2);
        expect(Feed.parse(body,new JSONArray().put(off)).getJSONObject(off.getString("id")).getInt("free")==2,"recovery");
        JSONArray all=new JSONArray(stations.toString()).put(off).put(Campus.metadata(area.getJSONObject(1)));
        expect(PhoneInbox.scope("新1宿舍楼有空位吗",all).contains(off.getString("id")),"new dorm");
        expect(PhoneInbox.scope("硕博公寓有空位吗",all).size()==1,"dorm not confused with 11");
        expect(PhoneInbox.scope("五教2号机有空位吗",all).contains("class2"),"old dorm");
        expect(Campus.describe(area,new JSONArray(),true).contains("尚未添加"),"ambiguous add stops");
        for(String name:new String[]{"理工大学家属区20号楼","北京理工大学家属区学生公寓","海淀区理工大学生活区主楼","理工大学教职工公寓","校外理工大学教学楼","理工大学7号公寓（烧了）"})
            expect(!Campus.campus(name),"deny off-campus or disabled");
        for(String name:new String[]{"理工大学主楼尾楼西侧","北京理工大学硕博公寓C区车棚2号机","理工大学教工食堂","理工大学研究生教学楼北侧"})
            expect(Campus.campus(name),"school allow");
        JSONObject target=area.getJSONObject(1);
        String id=target.getString("id"),label=target.getString("name");
        expect("sample1".equals(Jump.campusId(body,target)),"resolve exact map equipment");
        JSONObject fake=new JSONObject().put("hook","testonly").put("desk",new JSONObject().put("class1","test"))
            .put("link","https://wx.99cda.com/cda-wx/deviceStorePage.do?openId="+"0000000000000000");
        String key=Feed.deskKey(fake,id);
        expect(key.length()==28&&!key.equals(Feed.deskKey(fake,off.getString("id"))),"per-site links");
        JSONObject data=new JSONObject().put(id,target);
        String notification=Feed.message(new JSONObject().put("ids",new JSONArray().put(id)),data,new JSONArray().put(target),now,Collections.singletonList(id),false);
        expect(!notification.contains("●")&&notification.contains(label),"no dot");
        Map<String,String> buttons=new HashMap<>();
        buttons.put(label,"weixin://dl/business/?t=offline");buttons.put("@pc:"+label,"station."+id+"."+key);
        String rich=Feed.compose(fake,notification,buttons).toString();
        expect(rich.contains("电脑查看")&&rich.contains("weixin:")&&rich.contains(key),"mobile and desktop links");
        expect(PhoneInbox.scope("家属区有空位吗",all).isEmpty(),"no off-campus answer");
    }
    void run()throws Exception{
        catalogCases();
        countCases();screenCases();
        expect(stations.length()==9,"stations");
        expect(PhoneInbox.scope("现在有哪些充电桩空闲",stations).size()==9,"real 23:53 query");
        expect(PhoneInbox.scope("11号公寓的充电桩有可用吗",stations).size()==2,"real 23:32 query");
        expect(PhoneInbox.scope("11号楼有空闲充电桩吗",stations).size()==2,"real 12:46 query");
        expect(PhoneInbox.scope("五教 2 号机还有空位吗？",stations).equals(Collections.singleton("class2")),"one device");
        expect(PhoneInbox.scope("五号教学楼",stations).size()==4,"alias");
        expect(PhoneInbox.scope("公寓3号机还有空位吗",stations).isEmpty(),"unknown");
        expect(PhoneInbox.scope("研究生教学楼北侧",stations).contains("grad"),"grad");
        for(String s:new String[]{"现在没空","https://example.org/空位","111","关闭充电桩推送","谢谢"})expect(PhoneInbox.scope(s,stations).isEmpty(),"ignore "+s);
        JSONArray fake=new JSONArray().put(msg(10,"教工食堂")).put(msg(11,"五教2号机")).put(msg(12,"教工食堂"));
        for(JSONObject x:new JSONObject[]{msg(13,"充电桩").put("deleted",true),msg(14,"充电桩").put("updated",true),msg(15,"充电桩").put("chat_id","wrong"),msg(16,"充电桩").put("sender",new JSONObject().put("id","x").put("sender_type","user")),msg(17,"充电桩").put("sender",new JSONObject().put("id",owner).put("sender_type","app")),msg(18,"充电桩").put("create_time",(now-601)*1000)})fake.put(x);
        String hash=PhoneInbox.fingerprint("五教2号机");
        expect(hash.equals(PhoneInbox.fingerprint("五教 ２ 号机？")),"normalized proof");
        expect(PhoneInbox.latest(fake,stations,group,owner,9,now,hash).sites.length()==0,"old question not matched");
        PhoneInbox.Batch b=PhoneInbox.latest(fake,stations,group,owner,9,now,null);
        expect(b.high==18&&b.sites.length()==1&&b.sites.getJSONObject(0).getString("id").equals("canteen"),"latest only, strict source");
        expect(!PhoneInbox.latest(fake,stations,group,owner,18,now,null).reply(),"no replay");
        expect(!PhoneInbox.latest(new JSONArray().put(msg(9,"五教").put("create_time",(now-181)*1000)),stations,group,owner,0,now,null).reply(),"no stale question");
        expect(!PhoneInbox.latest(new JSONArray().put(msg(10,"五教")).put(msg(11,"谢谢")),stations,group,owner,0,now,null).reply(),"do not answer earlier question");
        expect(!MobileFeishu.safePage("https://open.feishu.cn.bad/")&&!MobileFeishu.safePage("http://accounts.feishu.cn/")&&!MobileFeishu.safePage("https://a@open.feishu.cn/"),"invalid auth redirect");
        MobileFeishu c=new MobileFeishu(this,null);
        inbox.put(msg(8,"五教还有空位吗"));
        expect(c.begin(group).startsWith("https://open.feishu.cn/"),"setup");
        now+=6;c.authorizationStep();
        expect(store.has("client_id")&&!c.active(),"consent 1");
        expect(c.begin(group).startsWith("https://accounts.feishu.cn/"),"consent 2");
        now+=6;c.authorizationStep();
        expect(c.active()&&sends==0&&reads==0&&groups==0,"no reads on activation");
        JSONObject cfg=new JSONObject().put("from","23:00").put("to","07:00").put("ids",new JSONArray().put("class1"));
        expect(Feed.quiet(cfg,now),"Beijing nighttime");
        JSONObject rows=new JSONObject().put("class1",new JSONObject().put("free",3).put("total",10).put("status","online"));
        JSONObject prev=new JSONObject();
        expect(Feed.transitions(cfg,prev,rows,now).isEmpty(),"no automatic night alert");
        inbox.put(msg(9,"现在有哪些充电桩空闲"));now+=2;c.askOnce(group,PhoneInbox.fingerprint("现在有哪些充电桩空闲"),now-2);
        expect(sends==1&&reads==1&&groups==1&&store.getLong("cursor")==9,"one group check and one history on explicit question");
        c=new MobileFeishu(this,store);
        int idle=calls;
        for(int i=0;i<17280;i++){now+=5;c.authorizationStep();c.view();}
        expect(calls==idle&&sends==1&&refreshes==0,"no requests, retries or refreshes in full idle day");
        c.askOnce(group,null,now);
        expect(sends==1&&reads==2&&groups==2&&refreshes==1,"on-demand refresh without replay");
        now+=10;inbox.put(msg(10,"11号公寓的充电桩有可用吗"));solo=false;c.askOnce(group,null,now);
        expect(sends==1&&reads==2&&!store.getBoolean("validated"),"expanded group stops before history");
        solo=true;allow=false;now+=8;c.askOnce(group,null,now);
        expect(sends==2&&store.getLong("cursor")==10,"claim before post to avoid duplicate on lost receipt");
        idle=calls;
        allow=true;now+=70;c.authorizationStep();expect(sends==2&&calls==idle,"failure never causes background retry");
        now+=5;inbox.put(msg(11,"五教"));working=false;c.askOnce(group,null,now);expect(sends==2&&calls==idle,"paused");
        working=true;now+=2;c.askOnce(group,PhoneInbox.fingerprint("教工食堂"),now);expect(sends==2,"proof mismatch");
        now+=6;c.askOnce(group,null,now);expect(sends==3,"manual fallback after mismatch");
        now+=5;inbox.put(msg(12,"研究生教学楼北侧"));c.askOnce(group,PhoneInbox.fingerprint("研究生教学楼北侧"),now);
        expect(sends==4,"new station query");
        idle=calls;c.askOnce(group,null,now);expect(calls==idle,"double tap coalesced");
        now+=100;c.askOnce(group,hash,now-99);expect(calls==idle,"expired signal is inert");
        c.reset();expect(!c.active()&&store.length()==0,"disconnect");
        long seven=1797116400L;
        expect("07:00".equals(Feed.clock(seven)),"morning");
        expect(Feed.quiet(cfg,seven-1)&&!Feed.quiet(cfg,seven),"07:00 recovery");
        expect(Feed.transitions(cfg,prev,rows,seven).size()==1,"first morning notice");
        prev.put("class1",1);
        expect(Feed.transitions(cfg,prev,rows,seven+60).isEmpty(),"dedup");
        expect(Feed.transitions(cfg,prev,new JSONObject(),seven+90).isEmpty(),"offline unchanged");
        rows.getJSONObject("class1").put("free",0);Feed.transitions(cfg,prev,rows,seven+120);
        rows.getJSONObject("class1").put("free",1);expect(Feed.transitions(cfg,prev,rows,seven+180).size()==1,"new vacancy");
        String a=PhoneInbox.answer(stations,rows,seven);
        expect(a.contains("有 1 个空位")&&a.contains("已核实 1/9 台")&&a.contains("待核实"),"accurate answer");
        expect(!a.contains("fake_secret")&&!a.contains("fake2"),"no credentials");
        System.out.println("PhoneTest PASS "+checks+" checks");
    }
    public static void main(String[] args)throws Exception{
        PhoneTest t=new PhoneTest();
        t.stations=new JSONArray(Feed.read(new FileInputStream("app/src/main/assets/stations.json")));
        t.run();
    }
}
