import type { Person } from "@/lib/share-types";
import { Avatar, AvatarFallback, AvatarImage } from "@/kobra/ui/avatar";

export function PersonAvatar({
  person,
  size = "default",
}: {
  person: Person;
  size?: "xs" | "sm" | "default" | "lg";
}) {
  const initials = person.name
    .split(/\s+/)
    .slice(0, 2)
    .map((part) => part.charAt(0).toUpperCase())
    .join("");
  return (
    <Avatar size={size}>
      {person.avatar ? (
        <AvatarImage src={person.avatar} alt="" referrerPolicy="no-referrer" />
      ) : null}
      <AvatarFallback>{initials || "?"}</AvatarFallback>
    </Avatar>
  );
}
