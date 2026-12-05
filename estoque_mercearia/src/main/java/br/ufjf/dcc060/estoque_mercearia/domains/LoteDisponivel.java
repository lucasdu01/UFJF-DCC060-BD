package br.ufjf.dcc060.estoque_mercearia.domains;

import java.math.BigDecimal;
import java.time.LocalDate;

public class LoteDisponivel {
    private final int idLote;
    private final String produto;
    private final LocalDate dataValidade;
    private final BigDecimal quantidadeAtual;
    private final boolean vencido;

    public LoteDisponivel(int idLote, String produto, LocalDate dataValidade, BigDecimal quantidadeAtual, boolean vencido) {
        this.idLote = idLote;
        this.produto = produto;
        this.dataValidade = dataValidade;
        this.quantidadeAtual = quantidadeAtual;
        this.vencido = vencido;
    }

    public boolean isVencido() {
        return vencido;
    }

    public BigDecimal getQuantidadeAtual() {
        return quantidadeAtual;
    }

    public LocalDate getDataValidade() {
        return dataValidade;
    }

    public String getProduto() {
        return produto;
    }

    public int getIdLote() {
        return idLote;
    }

    @Override
    public String toString() {
        return "LoteDisponivel{" +
                "idLote=" + idLote +
                ", produto='" + produto + '\'' +
                ", dataValidade=" + dataValidade +
                ", quantidadeAtual=" + quantidadeAtual +
                ", vencido=" + vencido +
                '}';
    }
}