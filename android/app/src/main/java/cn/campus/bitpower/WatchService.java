package cn.campus.bitpower;
import android.app.*;
import android.content.*;
import java.util.concurrent.*;

public class WatchService extends Service {
    static final String CHANNEL="monitor_v1";
    static final int ID=41052;
    Engine engine;
    ScheduledFuture<?> job;
    private Notification status(String text){
        Intent home=new Intent(this,MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP);
        PendingIntent open=PendingIntent.getActivity(this,0,home,PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);
        PendingIntent stop=PendingIntent.getService(this,1,new Intent(this,WatchService.class).setAction("pause"),PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder builder=new Notification.Builder(this,CHANNEL).setSmallIcon(R.drawable.status_plug).setLargeIcon(LocalAlerts.badge(this)).setColor(0xff00776b).setContentTitle("北理充电 · 监测中")
            .setContentText(text).setOnlyAlertOnce(true).setOngoing(true).setContentIntent(open)
            .setVisibility(Notification.VISIBILITY_PRIVATE).setCategory(Notification.CATEGORY_SERVICE);
        if(engine.listening){
            PendingIntent ask=PendingIntent.getService(this,2,new Intent(this,WatchService.class).setAction("answer"),PendingIntent.FLAG_IMMUTABLE);
            Notification.Action.Builder action=new Notification.Action.Builder(null,"回答刚才的问题",ask);
            if(android.os.Build.VERSION.SDK_INT>=31)action.setAuthenticationRequired(true);
            builder.addAction(action.build());
        }
        return builder.addAction(new Notification.Action.Builder(null,"暂停",stop).build()).build();
    }
    @Override public void onCreate(){
        super.onCreate(); engine=Engine.get(this);
        NotificationChannel ch=new NotificationChannel(CHANNEL,"监测运行状态",NotificationManager.IMPORTANCE_LOW);
        ch.setSound(null,null); ch.enableVibration(false);ch.setShowBadge(false);
        getSystemService(NotificationManager.class).createNotificationChannel(ch);
        getSystemService(NotificationManager.class).cancel(52);
    }
    @Override public int onStartCommand(Intent intent,int flags,int id){
        if(intent!=null&&"pause".equals(intent.getAction())){
            engine.running=false;engine.listening=false;engine.starting=false;
            getSharedPreferences("watch",MODE_PRIVATE).edit().putBoolean(Engine.WATCH,false).commit();
            Housekeeping.schedule(this,false);stopSelf();return START_NOT_STICKY;
        }
        engine.starting=false;
        if(!engine.running){stopSelf();return START_NOT_STICKY;}
        if(intent!=null&&"answer".equals(intent.getAction())&&engine.listening&&!getSystemService(KeyguardManager.class).isDeviceLocked()){
            final long at=Engine.now();
            Engine.worker.execute(()->{
                String outcome=engine.ask(null,at);
                if(engine.running)getSystemService(NotificationManager.class).notify(ID,status(outcome));
                last="";
            });
        }
        try{startForeground(ID,status(engine.summary));}
        catch(RuntimeException blocked){engine.foreground=false;stopSelf();return START_NOT_STICKY;}
        engine.foreground=true;
        if(job==null){
            job=Engine.worker.scheduleWithFixedDelay(()->{
                try{
                    if(!engine.running)return;
                    boolean quiet=Feed.quiet(engine.cfg,Engine.now());
                    engine.tick(true);
                    String label=quiet?"免打扰中 · "+engine.cfg.optString("to")+" 恢复":engine.summary;
                    if(engine.listening)label+=" · 按需问答";
                    if(engine.running&&!label.equals(last)){
                        getSystemService(NotificationManager.class).notify(ID,status(label));last=label;
                    }
                }catch(Exception e){engine.next=Engine.now()+60;engine.error="本轮监测失败，稍后重试";}
            },0,5,TimeUnit.SECONDS);
        }
        return START_STICKY;
    }
    @Override public void onTimeout(int startId,int type){
        engine.error="系统限制了后台时长，暂由系统补查，请打开应用恢复";
        stopSelf();
    }
    String last="";
    @Override public void onDestroy(){
        engine.foreground=false;engine.starting=false;
        if(job!=null)job.cancel(false);
        stopForeground(STOP_FOREGROUND_REMOVE);super.onDestroy();
    }
    @Override public android.os.IBinder onBind(Intent i){return null;}
}
