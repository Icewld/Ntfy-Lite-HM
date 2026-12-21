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
  // Source server label (friendly name of the NtfyServerConfig), used to
  // group messages in the UI when multiple servers are configured.
  server: string = '';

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

  // --- persistence (message history store) ---

  toRecord(): Record<string, string | number> {
    const o: Record<string, string | number> = {
      'id': this.id,
      'time': this.time,
      'topic': this.topic,
      'message': this.message,
      'title': this.title,
      'priority': this.priority,
      'server': this.server
    };
    return o;
  }

  static fromRecord(obj: Record<string, Object>): NtfyMessage | undefined {
    const m: NtfyMessage = new NtfyMessage();
    const id = obj['id'];
    if (typeof id !== 'string' || id.length === 0) {
      return undefined;
    }
    m.id = id;
    const time = obj['time'];
    if (typeof time === 'number') {
      m.time = time;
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
    const server = obj['server'];
    if (typeof server === 'string') {
      m.server = server;
    }
    return m;
  }
}