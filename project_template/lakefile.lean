import Lake
open Lake DSL

require VersoBlueprint from git "https://github.com/leanprover/verso-blueprint"@"v4.37.0"
package ProjectTemplate where
  precompileModules := false
  leanOptions := #[
    ⟨`experimental.module, true⟩,
    ⟨`weak.verso.blueprint.project, "ProjectTemplate"⟩,
    ⟨`weak.verso.blueprint.externalCode.strictResolve, true⟩,
    ⟨`weak.verso.blueprint.policies, "[{\"kind\":\"formalization\",\"sourceOrigin\":\"ProjectTemplate\",\"sourceFormat\":\"verso\",\"targetOrigin\":\"ProjectTemplate\",\"targetFormat\":\"lean\"}]"⟩
  ]

@[default_target]
lean_lib ProjectTemplate where
