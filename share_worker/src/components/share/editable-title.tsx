import { useState } from "react";
import { Input } from "@/kobra/ui/input";
import { useShare } from "@/lib/use-share";

export function EditableTitle() {
  const { item, isOwner, save } = useShare();
  const [draft, setDraft] = useState<string | null>(null);

  if (draft !== null) {
    const finish = async () => {
      const title = draft.trim();
      if (title && title !== item.title && !(await save({ title }))) return;
      setDraft(null);
    };
    return (
      <form
        className="max-w-xl"
        onSubmit={(event) => {
          event.preventDefault();
          void finish();
        }}
      >
        <Input
          autoFocus
          aria-label="Title"
          maxLength={200}
          value={draft}
          onChange={(event) => setDraft(event.target.value)}
          onBlur={() => void finish()}
          onKeyDown={(event) => {
            if (event.key === "Escape") setDraft(null);
          }}
        />
      </form>
    );
  }

  if (!isOwner) {
    return (
      <h1 className="text-xl leading-7 max-sm:line-clamp-2 max-sm:text-lg max-sm:leading-6 sm:truncate">
        {item.title}
      </h1>
    );
  }
  return (
    <h1 className="flex min-w-0 text-xl leading-7 max-sm:text-lg">
      <button
        type="button"
        title="Rename"
        className="-mx-1.5 truncate rounded-md px-1.5 text-start transition-colors duration-150 outline-none hover:bg-muted focus-visible:ring-3 focus-visible:ring-ring/50"
        onClick={() => setDraft(item.title)}
      >
        {item.title}
      </button>
    </h1>
  );
}
