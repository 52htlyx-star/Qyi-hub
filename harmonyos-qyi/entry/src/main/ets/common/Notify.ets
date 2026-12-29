/*
 * 状态变更通知（对应 Android 原版 NotificationManager + qyi_updates 渠道）
 * 注：OpenHarmony 6.1 起通知不再需要显式创建渠道。
 */
import notificationManager from '@ohos.notificationManager';

export class Notify {
  static async publish(title: string, text: string): Promise<void> {
    try {
      const request: notificationManager.NotificationRequest = {
        id: 1001,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: title,
            text: text
          }
        }
      };
      await notificationManager.publish(request);
    } catch (err) {
      // 无通知权限时静默降级
    }
  }
}
