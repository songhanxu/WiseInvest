import { memo } from "react";
import Markdown from "react-markdown";
import type { Components } from "react-markdown";
import remarkGfm from "remark-gfm";
import remarkBreaks from "remark-breaks";
import remarkCjkFriendly from "remark-cjk-friendly";

const plugins = [remarkGfm, remarkBreaks, remarkCjkFriendly];
const baseComponents: Components = {
  a: ({ node: _node, ...props }) => <a {...props} target="_blank" rel="noopener noreferrer" />,
  table: ({ node: _node, ...props }) => (
    <div className="chat-table-scroll" role="region" aria-label="分析数据表" tabIndex={0}>
      <table {...props} />
    </div>
  ),
  // Block external images in AI responses by default to prevent tracking pixels.
  img: () => null
};
const restrictedComponents: Components = {
  ...baseComponents,
  a: ({ children }) => <span>{children}</span>
};

export const ChatMarkdown = memo(function ChatMarkdown({ content, disableExternalContent = false }: { content: string; disableExternalContent?: boolean }) {
  return (
    <div className="chat-markdown">
      <Markdown remarkPlugins={plugins} components={disableExternalContent ? restrictedComponents : baseComponents}>{content}</Markdown>
    </div>
  );
});
