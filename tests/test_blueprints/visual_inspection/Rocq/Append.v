Require Import List.

Theorem app_length_mock : forall (l m : list nat),
  length (l ++ m) = length l + length m.
Proof. intros. apply app_length. Qed.
