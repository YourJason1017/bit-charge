package cn.campus.bitpower;

/**
 * Process-local edge detector, with no timers or network. Only non-editable text
 * below the exact group title can supply an ephemeral fingerprint. Opening or
 * scrolling a chat, seeing a bot reply and editing a draft are not send events.
 */
final class QuestionGate {
    int window=-1;
    long armedUntil=0,settleUntil=0;
    String before="";
    void clear(){window=-1;armedUntil=settleUntil=0;before="";}
    boolean watching(int id,long ms){return window==id&&(ms<armedUntil||ms<settleUntil);}
    static boolean title(String text){
        return text!=null&&text.replaceAll("[\\s\\u00a0\\u3000]","").matches("充电桩提醒(?:[（(]1[）)])?");
    }
    static String question(String text,org.json.JSONArray sites)throws Exception{
        if(text==null||text.isEmpty()||text.length()>140||text.contains("\n")||title(text))return "";
        String s=text.trim().replaceFirst("^(?:我[：:]|我发送的消息[，,])\\s*","");
        if(s.matches(".*(?:北理充电助手\\s*[·•]|已核实|待核实|同步通道|号可用|空闲数来自|已回复|电脑查看|常用设备|点击查看|充电桩提醒|复制链接).*"))return "";
        return Campus.command(s).isEmpty()&&PhoneInbox.scope(s,sites).isEmpty()?"":PhoneInbox.fingerprint(s);
    }
    // 'visible' is a fingerprint with a count suffix, never readable message content.
    String observe(int id,long ms,boolean button,boolean clicked,String visible){
        if(id!=window){clear();window=id;}
        if(clicked)settleUntil=ms+4000;
        if(button){
            if(armedUntil<=ms&&settleUntil<=ms)before=visible;
            armedUntil=ms+20000;
            return null;
        }
        if(ms<armedUntil){settleUntil=ms+4000;armedUntil=0;}
        if(ms>=settleUntil){clear();return null;}
        if(visible.isEmpty()||visible.equals(before))return null;
        int split=visible.indexOf('/');
        String proof=split<0?visible:visible.substring(0,split);
        if(!proof.matches("[0-9a-f]{64}"))return null;
        clear();
        return proof;
    }
}
