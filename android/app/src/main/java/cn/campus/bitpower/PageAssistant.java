package cn.campus.bitpower;
import android.accessibilityservice.*;
import android.app.*;
import android.content.*;
import android.graphics.Rect;
import android.os.*;
import android.view.accessibility.*;
import java.util.*;
import java.util.concurrent.TimeUnit;

/** Only wakes an authorized reply in the configured Feishu group. */
public final class PageAssistant extends AccessibilityService {
    static final String LARK="com.ss.android.lark";
    static volatile PageAssistant live;
    static boolean ready(){return live!=null;}
    final Handler main=new Handler(Looper.getMainLooper());
    final QuestionGate gate=new QuestionGate();
    Engine engine;
    int density,visited;
    long lastWake;
    String lastProof="";
    final Runnable clearProof=()->lastProof="";
    @Override protected void onServiceConnected(){
        super.onServiceConnected();
        engine=Engine.get(this);
        density=Math.max(1,Math.round(getResources().getDisplayMetrics().density));
        live=this;
    }
    void detach(){
        if(live==this)live=null;
        main.removeCallbacksAndMessages(null);gate.clear();
        lastProof="";
    }
    @Override public void onInterrupt(){gate.clear();}
    @Override public boolean onUnbind(Intent i){detach();return super.onUnbind(i);}
    @Override public void onDestroy(){detach();super.onDestroy();}
    boolean unlocked(){
        return getSystemService(PowerManager.class).isInteractive()&&!getSystemService(KeyguardManager.class).isDeviceLocked();
    }
    @Override public void onAccessibilityEvent(AccessibilityEvent event){
        if(live!=this)return;
        if(!unlocked()){gate.clear();return;}
        String pkg=str(event.getPackageName());
        if(!engine.listening||!LARK.equals(pkg)){gate.clear();return;}
        try{
            inspectGroup(event);
        }catch(RuntimeException ignored){gate.clear();}
    }
    static String str(CharSequence s){return s==null?"":s.toString().trim();}
    static boolean safe(AccessibilityNodeInfo n){
        return n!=null&&!n.isPassword()&&!n.isEditable()&&!str(n.getClassName()).endsWith("EditText");
    }
    static boolean sendLabel(String s){return s.matches("发\\s*送(?:消息)?|发\\s*送，按钮|Send");}
    static boolean sendClick(AccessibilityEvent e){
        AccessibilityNodeInfo n=e.getSource();
        try{
            if(n==null)return sendLabel(str(e.getContentDescription()));
            if(!safe(n)||!LARK.equals(str(n.getPackageName())))return false;
            return sendLabel(str(n.getText()))||sendLabel(str(n.getContentDescription()))
                ||str(n.getViewIdResourceName()).matches(".*:id/(?:iv_send|send|btn_send|btn_send_message|send_message|send_btn)");
        }finally{if(n!=null)n.recycle();}
    }
    int header(AccessibilityNodeInfo root,Rect win){
        List<AccessibilityNodeInfo> matches=root.findAccessibilityNodeInfosByText("充电桩提醒");
        int y=-1;
        for(AccessibilityNodeInfo n:matches){
            try{
                if(!safe(n)||!n.isVisibleToUser()||!LARK.equals(str(n.getPackageName())))continue;
                Rect r=new Rect();n.getBoundsInScreen(r);
                if(!r.isEmpty()&&r.centerY()-win.top<=112*density&&r.centerY()-win.top<win.height()/3
                    &&(QuestionGate.title(str(n.getText()))||QuestionGate.title(str(n.getContentDescription())))){
                    y=Math.max(y,r.bottom);
                }
            }finally{n.recycle();}
        }
        return y;
    }
    boolean sendShown(AccessibilityNodeInfo root,Rect win){
        List<AccessibilityNodeInfo> buttons=root.findAccessibilityNodeInfosByText("发送");
        boolean yes=false;
        for(AccessibilityNodeInfo n:buttons){
            try{
                if(!safe(n)||!n.isVisibleToUser()||!n.isEnabled())continue;
                Rect r=new Rect();n.getBoundsInScreen(r);
                if(r.centerX()>win.centerX()&&r.centerY()>win.top+win.height()/4&&
                   (sendLabel(str(n.getText()))||sendLabel(str(n.getContentDescription()))))yes=true;
            }finally{n.recycle();}
        }
        return yes;
    }
    static final class Candidate {
        int cutoff=Integer.MAX_VALUE;
        final TreeMap<Integer,String> lines=new TreeMap<>();
        String key(){
            Map.Entry<Integer,String> x=lines.lowerEntry(cutoff);
            if(x==null)return "";
            String v=x.getValue();int n=0;
            for(String k:lines.headMap(cutoff).values())if(v.equals(k))n++;
            return v+"/"+n;
        }
    }
    void questionNodes(AccessibilityNodeInfo n,int depth,int header,Candidate q){
        if(++visited>420||depth>32||n==null||!LARK.equals(str(n.getPackageName())))return;
        if(!safe(n)){
            if(n.isVisibleToUser()&&!n.isPassword()){
                Rect r=new Rect();n.getBoundsInScreen(r);
                if(r.top>header)q.cutoff=Math.min(q.cutoff,r.top);
            }
            return;
        }
        if(n.isVisibleToUser()){
            Rect r=new Rect();n.getBoundsInScreen(r);
            if(!r.isEmpty()&&r.centerY()>header&&r.bottom<=q.cutoff){
                String s=str(n.getText());
                if(s.isEmpty()&&n.getChildCount()==0)s=str(n.getContentDescription());
                if(!s.isEmpty()){
                    try{
                        String p=QuestionGate.question(s,engine.sites);
                        if(!p.isEmpty())q.lines.put(r.centerY(),p);
                    }catch(Exception ignored){}
                }
            }
        }
        for(int i=0;i<n.getChildCount()&&visited<420;i++){
            AccessibilityNodeInfo ch=n.getChild(i);
            try{questionNodes(ch,depth+1,header,q);}finally{if(ch!=null)ch.recycle();}
        }
    }
    final Runnable afterSend=()->{
        if(live==this&&engine.listening&&unlocked())try{inspectGroup(null);}catch(RuntimeException ignored){gate.clear();}
    };
    void inspectGroup(AccessibilityEvent event){
        AccessibilityNodeInfo root=getRootInActiveWindow();
        try{
            if(root==null||!LARK.equals(str(root.getPackageName()))){gate.clear();return;}
            Rect win=new Rect();root.getBoundsInScreen(win);
            int head=header(root,win),id=root.getWindowId();
            if(head<0){gate.clear();return;}
            boolean clicked=event!=null&&event.getEventType()==AccessibilityEvent.TYPE_VIEW_CLICKED&&sendClick(event);
            long ms=SystemClock.elapsedRealtime();
            boolean button=sendShown(root,win);
            if(!clicked&&!button&&!gate.watching(id,ms))return;
            Candidate q=new Candidate();visited=0;
            questionNodes(root,0,head,q);
            String proof=gate.observe(id,ms,button,clicked,q.key());
            if(clicked){main.removeCallbacks(afterSend);main.postDelayed(afterSend,400);}
            if(proof==null||proof.equals(lastProof)&&ms-lastWake<5000)return;
            lastProof=proof;lastWake=ms;
            main.removeCallbacks(clearProof);main.postDelayed(clearProof,5000);
            long sent=Engine.now();
            main.removeCallbacks(afterSend);
            // One delayed read lets the just-sent message reach Feishu. It never reschedules.
            Engine.worker.schedule(()->{
                if(live==this&&engine.listening&&engine.running)engine.ask(proof,sent);
            },1300,TimeUnit.MILLISECONDS);
        }finally{if(root!=null)root.recycle();}
    }
}
