// The projects' right-click menus and their name dialog. A mod can't pass arguments to another's
// commands, so the sidebar opens this mod again as the overlay, with what was clicked as props.
import { div } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import { props, openOverlay, closeOverlay, theme } from "herdr";
import { savedProjects, saveProjects, renameProject, deleteProject, makeMainChat } from "./projects.js";
import { projectFromChat, moveToProject, resumeChat, focusedPlace, askPlace } from "./chats.js";

const ITEM_HEIGHT = 30;

// What a right-click on a project's header, a running chat (from a project or the tree) or an
// ended one opens. target: { menu, chat, projectId }.
export function openProjectMenu(target) {
  const items = MENUS[target.menu](target, savedProjects());
  openOverlay({ mod: "tree", kind: "popup", width: 240, height: items.length * ITEM_HEIGHT + 10, props: { projects: target } });
}

// A project's name: a new one's (with `chat` its main chat, else a new one started at `place`) or
// a rename's.
export function askProjectName(ask) {
  openOverlay({ mod: "tree", kind: "dialog", width: 420, height: 200, props: { projects: ask } });
}

// A new chat in a project: the picker of where, offering first where its main chat ran.
export function askChatIn(projectId) {
  const project = savedProjects().find((p) => p.id === projectId);
  const main = project?.chats[0];
  askPlace({ start: "project-chat", projectId, title: `New chat in ${project?.name ?? "project"}` }, main ? { machine: main.machine, folder: main.folder } : focusedPlace());
}

export function askLooseChat() {
  askPlace({ start: "loose", title: "New chat" }, focusedPlace());
}

// The overlay this copy of the mod is, from its props.
export function projectOverlay(target, cx) {
  return target.ask ? new NameDialog(target, cx) : new Menu(target);
}

const MENUS = {
  project: ({ projectId }, projects) => [
    ["New chat…", () => askChatIn(projectId)],
    ["Rename…", () => askProjectName({ ask: "rename", projectId, name: nameOf(projects, projectId) })],
    ["Delete project", () => saveProjects(deleteProject(savedProjects(), projectId))],
  ],
  running: ({ chat, projectId }, projects) => [
    ...mainChatItem(chat, projectId, projects),
    ...moveItems(chat, projectId, projects),
    ["New project from this chat…", () => askProjectName({ ask: "new-project", chat })],
    ...(projectId ? [[`Take out of ${nameOf(projects, projectId)}`, () => moveToProject(chat, null)]] : []),
  ],
  ended: ({ chat, projectId }, projects) => [
    ["Resume", () => resumeChat(chat.id)],
    ...mainChatItem(chat, projectId, projects),
    ...moveItems(chat, projectId, projects),
    [`Remove from ${nameOf(projects, projectId)}`, () => moveToProject(chat, null)],
  ],
};

function mainChatItem(chat, projectId, projects) {
  const project = projects.find((p) => p.id === projectId);
  if (!project || project.chats[0]?.id === chat.id) return [];
  return [["Make main chat", () => saveProjects(makeMainChat(savedProjects(), chat.id))]];
}

function moveItems(chat, projectId, projects) {
  return projects.filter((p) => p.id !== projectId).map((p) => [`Move to ${p.name}`, () => moveToProject(chat, p.id)]);
}

// An overlay's work outlasting it could be cut short, so it closes once a chat has started.
function closeAfter(action, cx) {
  const overlay = props().overlay;
  cx.spawn(async () => {
    try {
      await action();
    } finally {
      closeOverlay(overlay);
    }
  });
}

function nameOf(projects, projectId) {
  return projects.find((p) => p.id === projectId)?.name ?? "project";
}

class Menu {
  constructor(target) {
    this.target = target;
  }

  render() {
    const t = theme();
    const items = MENUS[this.target.menu](this.target, savedProjects());
    return v_flex().id("project-menu").size_full().p(5).bg(t.popover).text_color(t.foreground)
      .children(items.map(([label, action], i) => h_flex().id(`project-menu-${i}`).h(ITEM_HEIGHT).flex_none().px(10).items_center()
        .rounded(5).text_size(12.5).cursor_pointer().hover((s) => s.bg(t.hover))
        .on_click((_e, cx) => closeAfter(action, cx))
        .child(div().truncate().child(label))));
  }
}

const ASKS = {
  "new-project": { title: "New project", value: () => "", save: (ask, name) => (ask.chat ? projectFromChat(name, ask.chat) : askPlace({ start: "new-project", name, title: `New project ${name}` }, focusedPlace())) },
  rename: { title: "Rename project", value: (ask) => ask.name, save: (ask, name) => saveProjects(renameProject(savedProjects(), ask.projectId, name)) },
};

// As rename-session's dialog: Enter saves, Esc cancels; an empty name saves nothing.
class NameDialog {
  constructor(ask, cx) {
    this.ask = ask;
    const value = ASKS[ask.ask].value(ask);
    this.input = InputState.new({ value });
    this.input.set_selected_range({ start: 0, end: value.length });
    this.input.on("submit", (_e, cx) => this.save(cx));
    this.input.focus();
    // As the shipped prompt mod: the dialog can take focus back while it opens.
    cx.timer.after(600, () => this.input.focus());
    this.handle = cx.focus_handle();
  }

  save(cx) {
    const name = this.input.value().trim();
    closeAfter(async () => name && ASKS[this.ask.ask].save(this.ask, name), cx);
  }

  render() {
    const t = theme();
    const close = () => closeOverlay(props().overlay);
    const button = (id, text, primary, action) => h_flex().id(id).h(32).px(14).items_center()
      .border_1().border_color(primary ? t.solid : t.input).bg(primary ? t.solid : t.raised)
      .text_color(primary ? t.solid_foreground : t.foreground).text_size(12.5).font_medium().cursor_pointer()
      .hover((s) => s.opacity(0.88)).on_click(action).child(text);
    return v_flex().id("project-name").track_focus(this.handle)
      .on_key_down((e, cx) => { if (e.key === "escape") { close(); cx.stop_propagation(); } })
      .w_full().min_h(0).p(18).bg(t.popover).text_color(t.foreground)
      .child(div().pb(12).text_size(15).font_semibold().child(ASKS[this.ask.ask].title))
      .child(Input.new(this.input).h(36).px(10).border_1().border_color(t.accent).bg(t.background).text_size(12.8).text_color(t.foreground))
      .child(h_flex().pt(20).gap(8).justify_end()
        .child(button("project-name-cancel", "Cancel", false, close))
        .child(button("project-name-save", "Save", true, (_e, cx) => this.save(cx))));
  }
}
