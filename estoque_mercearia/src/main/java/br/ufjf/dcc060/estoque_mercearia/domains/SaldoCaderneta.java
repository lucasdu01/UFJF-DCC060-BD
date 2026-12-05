package br.ufjf.dcc060.estoque_mercearia.domains;

import java.math.BigDecimal;

public class SaldoCaderneta {

    private final String cliente;
    private final String telefone;
    private final BigDecimal limiteCredito;
    private final BigDecimal totalDebitos;
    private final BigDecimal totalPagamentos;
    private final BigDecimal saldoDevedor;
    private final boolean acimaDoLimite;

    public SaldoCaderneta(String cliente, String telefone, BigDecimal limiteCredito,
                          BigDecimal totalDebitos, BigDecimal totalPagamentos,
                          BigDecimal saldoDevedor, boolean acimaDoLimite) {
        this.cliente = cliente;
        this.telefone = telefone;
        this.limiteCredito = limiteCredito;
        this.totalDebitos = totalDebitos;
        this.totalPagamentos = totalPagamentos;
        this.saldoDevedor = saldoDevedor;
        this.acimaDoLimite = acimaDoLimite;
    }

    public String getCliente() {
        return cliente;
    }

    public String getTelefone() {
        return telefone;
    }

    public BigDecimal getLimiteCredito() {
        return limiteCredito;
    }

    public BigDecimal getTotalDebitos() {
        return totalDebitos;
    }

    public BigDecimal getTotalPagamentos() {
        return totalPagamentos;
    }

    public BigDecimal getSaldoDevedor() {
        return saldoDevedor;
    }

    public boolean isAcimaDoLimite() {
        return acimaDoLimite;
    }

    @Override
    public String toString() {
        return "SaldoCaderneta[cliente=" + cliente + ", saldoDevedor=" + saldoDevedor
                + ", acimaDoLimite=" + acimaDoLimite + "]";
    }
}