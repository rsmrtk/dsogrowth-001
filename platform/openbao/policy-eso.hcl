# ESO читає лише платформні секрети; для OpenMRS на етапі 4 додається окремий шлях.
path "secret/data/platform/*" {
  capabilities = ["read"]
}
