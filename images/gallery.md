# Galeria

Dez quadros de 320×240 gerados pelo simulador do circuito, com a paleta do HDMI. O zoom é o deslocamento inteiro do hardware, de 0 a 25: cada passo divide a janela por dois. No zoom 0 a largura é cerca de 4,06.

A tela desenha a parte imaginária positiva para baixo. Para a figura ficar na orientação usual, com o positivo para cima, o `make image` recebe o imaginário com o sinal trocado. A tabela guarda o centro matemático da vista.

| | Lugar | Re | Im | Zoom |
| --- | --- | ---: | ---: | ---: |
| 1 | Vista inicial | 0 | 0 | 0 |
| 2 | Conjunto enquadrado | −0,6 | 0 | 1 |
| 3 | Bulbo de período 2 | −1 | 0 | 2 |
| 4 | Bulbo de período 3 | −0,122561 | 0,744862 | 3 |
| 5 | Vale dos cavalos-marinhos | −0,743643887 | 0,131825904 | 8 |
| 6 | Vale dos elefantes | 0,285 | 0,0115 | 7 |
| 7 | Espiral quádrupla | −0,46635 | −0,62716 | 9 |
| 8 | Mini Mandelbrot | −1,768778833 | −0,001739 | 6 |
| 9 | Antena | −1,45 | 0 | 5 |
| 10 | Média de ouro | −0,39054087 | −0,586787907 | 5 |

O ponto 10 é o parâmetro da média de ouro na borda do cardióide. O disco de Siegel desse parâmetro aparece no conjunto de Julia, não neste quadro do conjunto de Mandelbrot. Com 255 iterações a borda não fica lisa, então a figura não leva esse nome.

Os centros 5 a 8 são paragens conhecidas do conjunto. O zoom de cada uma foi escolhido para a estrutura ainda aparecer com o teto de 255 iterações. A espiral quádrupla está enquadrada nos braços, um pouco ao lado do ponto publicado −0,458 − 0,633i, que nesse teto só mostrava a costa ao redor.

```bash
make image                                          # 1
make image RE=-0.6 IM=0 ZOOM=1                      # 2
make image RE=-1 IM=0 ZOOM=2                        # 3
make image RE=-0.122561 IM=-0.744862 ZOOM=3        # 4
make image RE=-0.743643887 IM=-0.131825904 ZOOM=8  # 5
make image RE=0.285 IM=-0.0115 ZOOM=7              # 6
make image RE=-0.46635 IM=0.62716 ZOOM=9           # 7
make image RE=-1.768778833 IM=0.001739 ZOOM=6      # 8
make image RE=-1.45 IM=0 ZOOM=5                    # 9
make image RE=-0.3905408702184 IM=0.586787907347 ZOOM=5  # 10
```

![Vista inicial](01-inicial.png)
![Conjunto enquadrado](02-conjunto.png)
![Bulbo de período 2](03-bulbo-periodo-2.png)
![Bulbo de período 3](04-bulbo-periodo-3.png)
![Vale dos cavalos-marinhos](05-vale-dos-cavalos-marinhos.png)
![Vale dos elefantes](06-vale-dos-elefantes.png)
![Espiral quádrupla](07-espiral-quadrupla.png)
![Mini Mandelbrot](08-mini-mandelbrot.png)
![Antena](09-antena.png)
![Média de ouro](10-media-de-ouro.png)
