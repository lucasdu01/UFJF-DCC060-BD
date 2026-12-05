package br.ufjf.dcc060.estoque_mercearia.domains;

public class FuncionarioOpcao {

    private final int id;
    private final String nome;

    public FuncionarioOpcao(int id, String nome) {
        this.id = id;
        this.nome = nome;
    }

    public int getId() {
        return id;
    }

    public String getNome() {
        return nome;
    }

    @Override
    public String toString() {
        return "FuncionarioOpcao{" +
                "id=" + id +
                ", nome='" + nome + '\'' +
                '}';
    }
}