(* Shown, not checked: Blueprint has no Rocq provider yet. *)
Require Import List PArith Sorting.Permutation.
Import ListNotations.

Fixpoint insert (a : positive) (l : list positive) : list positive :=
  match l with
  | [] => [a]
  | b :: l' => if Pos.leb a b then a :: b :: l' else b :: insert a l'
  end.

Fixpoint insertion_sort (l : list positive) : list positive :=
  match l with
  | [] => []
  | b :: l' => insert b (insertion_sort l')
  end.

Theorem insertion_sort_perm :
  forall l : list positive, Permutation (insertion_sort l) l.
Proof.
  induction l as [| b l IH]; simpl; [constructor |].
  assert (H : forall a m, Permutation (insert a m) (a :: m)).
  { intros a m; induction m as [| c m IHm]; simpl; [constructor |].
    destruct (Pos.leb a c); [constructor |].
    eapply perm_trans; [apply perm_skip, IHm | apply perm_swap]. }
  eapply perm_trans; [apply H | apply perm_skip, IH].
Qed.
