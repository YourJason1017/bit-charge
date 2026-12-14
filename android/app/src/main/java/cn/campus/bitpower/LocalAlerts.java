package cn.campus.bitpower;

import android.app.*;
import android.content.*;
import java.io.IOException;

/** A separate, audible system channel. Works without a bot, account or other app. */
final class LocalAlerts {
    static final String ID="vacancy_v1";
    static final int NOTICE=41347;
    static android.graphics.Bitmap badge(Context context){
        android.graphics.Bitmap image=android.graphics.Bitmap.createBitmap(144,144,android.graphics.Bitmap.Config.ARGB_8888);
        android.graphics.Canvas canvas=new android.graphics.Canvas(image);
        android.graphics.Path clip=new android.graphics.Path();
        clip.addCircle(72,72,72,android.graphics.Path.Direction.CW);
        canvas.clipPath(clip);
        for(int id:new int[]{R.drawable.backdrop,R.drawable.logo}){
            android.graphics.drawable.Drawable layer=context.getDrawable(id);
            int edge=id==R.drawable.logo?-13:0;
            layer.setBounds(edge,edge,144-edge,144-edge);layer.draw(canvas);
        }
        return image;
    }
    static boolean allowed(Context ctx){
        NotificationManager m=ctx.getSystemService(NotificationManager.class);
        if(m==null||!m.areNotificationsEnabled())return false;
        NotificationChannel c=m.getNotificationChannel(ID);
        return c==null||c.getImportance()!=NotificationManager.IMPORTANCE_NONE;
    }
    static void send(Context ctx,String message,boolean test)throws Exception{
        NotificationManager m=ctx.getSystemService(NotificationManager.class);
        NotificationChannel ch=new NotificationChannel(ID,"充电桩空位提醒",NotificationManager.IMPORTANCE_HIGH);
        ch.setDescription("恢复监测时的空位汇总，以及新腾出的插座");
        ch.setShowBadge(true);
        m.createNotificationChannel(ch);
        if(!allowed(ctx))throw new IOException("notifications off");
        Intent home=new Intent(ctx,MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP|Intent.FLAG_ACTIVITY_CLEAR_TOP);
        PendingIntent open=PendingIntent.getActivity(ctx,31,home,PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);
        String[] lines=message.split("\\n");
        String title=test?"北理充电 · 本机测试":lines.length>2?lines[2]:"北理充电 · 有空位";
        StringBuilder body=new StringBuilder();
        for(int i=3;i<lines.length;i++){
            if(lines[i].startsWith("空闲数来自")||lines[i].startsWith("未核实设备"))continue;
            if(body.length()>0)body.append('\n');
            body.append(lines[i]);
        }
        if(body.length()==0)body.append("点击查看所有充电桩的状态");
        Notification n=new Notification.Builder(ctx,ID).setSmallIcon(R.drawable.status_plug).setLargeIcon(badge(ctx))
            .setColor(0xff00776b).setContentTitle(title).setContentText(body.toString().split("\\n")[0])
            .setStyle(new Notification.BigTextStyle().bigText(body.toString())).setAutoCancel(true)
            .setContentIntent(open).setCategory(Notification.CATEGORY_STATUS).setVisibility(Notification.VISIBILITY_PRIVATE)
            .setTimeoutAfter(10*60*1000L).build();
        m.notify(NOTICE,n);
    }
}
