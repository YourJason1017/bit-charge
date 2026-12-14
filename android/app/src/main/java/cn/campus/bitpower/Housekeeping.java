package cn.campus.bitpower;
import android.content.*;
import android.app.job.*;

/** Only armed after a local Start tap, never after Pause. Uses Android's own job budget. */
public final class Housekeeping extends JobService {
    static final int JOB=33129;
    static void schedule(Context c,boolean enabled){
        JobScheduler manager=c.getSystemService(JobScheduler.class);
        if(manager==null)return;
        try{
            if(!enabled){manager.cancel(JOB);return;}
            if(manager.getPendingJob(JOB)!=null)return;
            JobInfo ji=new JobInfo.Builder(JOB,new ComponentName(c,Housekeeping.class))
             .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPersisted(true)
             .setPeriodic(15L*60*1000).build();
            manager.schedule(ji);
        }catch(RuntimeException unavailable){}
    }
    static boolean start(Context c,Engine engine){
        if(!engine.running||engine.foreground||engine.starting)return false;
        engine.starting=true;
        try{
            c.startForegroundService(new Intent(c,WatchService.class));
            return true;
        }catch(RuntimeException blocked){
            engine.starting=false;
            engine.error="未能启动常驻监测，已保留系统补查，请回到应用重试";
            return false;
        }
    }
    volatile boolean cancelled;
    @Override public boolean onStartJob(JobParameters params){
        Engine e=Engine.get(this);
        if(!e.running||e.foreground&&Engine.now()-e.serviceBeat<90)return false;
        cancelled=false;
        Engine.worker.execute(()->{
            try{if(!cancelled&&e.running&&(!e.foreground||Engine.now()-e.serviceBeat>=90))e.tick(false);}
            finally{if(!cancelled)jobFinished(params,false);}
        });
        return true;
    }
    @Override public boolean onStopJob(JobParameters params){cancelled=true;return false;}
    public static final class Restart extends BroadcastReceiver {
        @Override public void onReceive(Context c,Intent intent){
            String action=intent.getAction();
            if(!Intent.ACTION_BOOT_COMPLETED.equals(action)&&!Intent.ACTION_MY_PACKAGE_REPLACED.equals(action))return;
            if(Intent.ACTION_MY_PACKAGE_REPLACED.equals(action)){
                android.app.NotificationManager nm=c.getSystemService(android.app.NotificationManager.class);
                nm.cancel(52);nm.cancel(347);
            }
            if(!c.getSharedPreferences("watch",Context.MODE_PRIVATE).getBoolean(Engine.WATCH,false))return;
            Engine e=Engine.get(c);
            if(!e.running)return;
            schedule(c,true);
            start(c,e);
        }
    }
}
