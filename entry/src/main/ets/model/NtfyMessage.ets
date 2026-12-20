export class NtfyMessage {
  id: string = '';
  time: number = 0;
  expires: number = 0;
  event: string = '';
  topic: string = '';
  message: string = '';
  title: string = '';
  priority: number = 3;
  tags: string[] = [];
  click: string = '';

  static fromJson(obj: Record<string, Object>): NtfyMessage {
    const m: NtfyMessage = new NtfyMessage();
    const id = obj['id'];
    if (typeof id === 'string') {
      m.id = id;
    }
    const time = obj['time'];
    if (typeof time === 'number') {
      m.time = time;
    }
    const expires = obj['expires'];
    if (typeof expires === 'number') {
      m.expires = expires;
    }
    const event = obj['event'];
    if (typeof event === 'string') {
      m.event = event;
    }
    const topic = obj['topic'];
    if (typeof topic === 'string') {
      m.topic = topic;
    }
    const message = obj['message'];
    if (typeof message === 'string') {
      m.message = message;
    }
    const title = obj['title'];
    if (typeof title === 'string') {
      m.title = title;
    }
    const priority = obj['priority'];
    if (typeof priority === 'number') {
      m.priority = priority;
    }
    const tags = obj['tags'];
    if (Array.isArray(tags)) {
      m.tags = tags as string[];
    }
    const click = obj['click'];
    if (typeof click === 'string') {
      m.click = click;
    }
    return m;
  }
}